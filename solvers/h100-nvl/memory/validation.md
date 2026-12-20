# Cooperative grid and layout validation

## Release preparation, 2026-12-18

The implementation is tg12 in mixed.md. The new
layout uses all 35 choices of three of seven physical
clusters in a sweep of disposable model weights. A
four-row group shares its activation across four
output tiles and weights across four successive
192-row tiles. Each block sends 12 KiB of the
activation and 16 KiB of the weights at a full
stage. This replaces the 6 KiB and 32 KiB transfers
of the original two-row main group. The total
received remains 112 KiB. In the cooperative first
product four of the seven groups use this layout.
The two original groups computing rows four and
five use the two-row mapping. The final group has
eight producers, with eight readers that visit the
four quarters of the output in turn. The last 20
blocks are independent. For the other three full
products all seven main groups use four rows.
Activation row ownership is fixed before the first
run, independent of user inputs. Each new input
still requires its own weights and biases.

The portable fallback maintains its existing
2 by 4 and 1 by 2 clusters. Partial grids keep
the earlier schedule. A normal main group uses
seven release targets on every step, one per
reader of either operand. Retained stages omit
only the weight transfer. No asymmetric weights,
whole-panel senders, clock diagnostics, device
configuration changes or other experimental
mappings are in the worker.

### Build checks

```sh
set -eu
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
./target/release/tpow-kat check tests/vectors/tpow-v1.json
python3 tools/check-repo.py
du -sb solvers/h100-nvl
git diff --check
git status -sb
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/tg12-sm90a
sha256sum build/tg12-sm90a
```

The host tests, Rust known answers and repository
checks passed. The sandboxed build used bubblewrap,
seccomp, CUDA 12.8.93, CUTLASS v3.9.2 and sm_90a.
The worker SHA-256 before and after transfer was
`76b2f9b659ba4aa5bfa2379d0cab549e393b8afe594791a40f7a061d89714c59`. All files in the harness
transfer were checked by SHA-256 before launch.

### Full range of step counts

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -c "$worker/main.cpp" -o main128.o
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$worker" -I "." -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v main128.o amx.cpp tpow_solver.cu -lcublasLt -lcublas -o "$tmp/bin134/tg12v"
REPLAY=2 timeout -k3 134 python3 -u /workspace/scope/bounds.py origoff tg12 tg12v
```

These three workers omit the initial delay and optional
AMX path for direct comparison. origoff is fdb2f20
with CUDA 13.4.92, tg12 uses the same compiler, and
tg12v uses CUDA 12.8.93 above. All passed the 512-unit
known answer. Outputs agreed on all 428 requests,
12,880,243 units per worker from 404 distinct seeds.
The 71 requests ending at 2^59 include the last valid
unit. Check at and either side of the boundaries for
each of 128 step counts, 2, 3, 4, 8, 12 and 16 grids,
and at counter carries including 2^32 and 2^40.
Change the seed and reuse an earlier one on varying
lengths, then run the input from the one-sender failure
twice. All six full-length buffers for that test had
SHA-256 `9aaaf6916d7af09325c877df42a5002cc2120a683f4b505376930c43181c3dd3`.
These are correctness tests only.

I checked 144 unique digests across 85 seeds with
`./target/release/tpow-kat digests tpow-v1 "$seed" "$unit" 1`.
All matched, from unit zero to 576,460,752,303,423,487.
This includes the earlier failing unit 866,521,904,051
and samples at grid and bundle boundaries.

### Lineage and test conditions

The starting point is fdb2f20, the source of 7bc77a09.
Our earlier 313e3305 and b273646b add the model build,
smaller final grid and first product pipeline. See
launch.md for the previous worker, the provenance of
its scheduling and channel order, and its hardware
results. All scheduling changes from placement.md
through mixed.md compute the same signed integer
products. No seed, unit or harness changes the choice
of arithmetic. The transfer selector does not time
user data. The original unconditional 175 s delay
remains in tpow_init. A separate set of diagnostic
binaries omitted that delay and the AMX helper for
paired comparisons only. They are excluded from
the source archive.

### Yukon commands on the compiler host

```sh
yukon setup --track h100-nvl
yukon run --track h100-nvl
sha256sum build/tg12-sm90a build/h100-nvl/solver
cmp -l build/tg12-sm90a build/h100-nvl/solver
```

Both commands exited with code 1 because the local
build host lacks nvidia-smi. The first verified the
toolchain and tiny KAT before the driver check. The
second built the solver in the sandbox before reaching
the GPU query. Hash of the latter executable
`1c7777899d13997991cb4af15af4d9469c9c8dc8469cd4c790a633c62dd09665`.
The two executables differed only in 20 bytes of the
GNU build ID and 10 bytes of a temporary directory
name preceding main.o.

### Second NVL, full-length comparisons

A 310 W NVIDIA H100 NVL, driver 595.112.07, Xeon
Platinum 8452Y. CUDA 13.4.92, sm_90a and CUTLASS
v3.9.2 for both workers. The q14ctl untouched
arithmetic measurement for this device is in
whole.md. As in mixed.md, fresh seeds and indices
with zero initial delay and no AMX in both
development executables. Seven seconds of idle
followed by a starting gate of 55 °C per request.
Restart both executables after four comparisons,
reversing the initial order. Observed mean starting
temperature 41.875 °C for each. The two sets ran
during the initial waits of different local-gpu workers,
ending 39 and 41 seconds before the end of those
waits. No overlap with benchmark computation.

```sh
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' -e '/v,m=solve(b,seed,first,n)/i\        time.sleep(7);gate_temp=cool()' -e '/solve(bins\[0\],secrets.token_hex(32)/d' -e 's/67)):return$/67)):return t/' -e 's/m.update(tele(m));/m.update(tele(m));m[\x27gate_temp\x27]=gate_temp;/' -e '/^        cool()$/d' /workspace/mirror.py >cold.py
REPS=2 UNITS=4194304 WARM=0 GATE=55 timeout -k2 145 python3 -u cold.py origoff tg12
sed -e '/^    for b in bins:start(b)$/d' -e '/^        h=w\[b\]$/i\        start(b)' -e '/v,m=solve(b,seed,first,n)/i\        time.sleep(7);gate_temp=cool()' -e '/solve(bins\[0\],secrets.token_hex(32)/d' -e 's/67)):return$/67)):return t/' -e 's/m.update(tele(m));/m.update(tele(m));m[\x27gate_temp\x27]=gate_temp;/' -e '/^        cool()$/d' -e 's/k=(i+warm)%len(bins)/k=(1+i+warm)%len(bins)/' /workspace/mirror.py >cold.py
REPS=2 UNITS=4194304 WARM=0 GATE=55 timeout -k2 145 python3 -u cold.py origoff tg12
```

| Job | Worker | Inputs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Change % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q14p1 | origoff | 4 | 1006.996 | 60.28 | 1.33 | 990.0 | 308.56 | 53 | 0x4 | 0.0088 | +0.000 | 0.000 |
| q14p1 | tg12 | 4 | 1008.950 | 60.40 | 1.97 | 990.0 | 308.56 | 53 | 0x4 | 0.0100 | +0.591 | 0.026 |
| q14p2 | tg12 | 4 | 1011.481 | 60.55 | 1.61 | 1012.5 | 308.35 | 53 | 0x4 | 0.0090 | +1.195 | 0.727 |
| q14p2 | origoff | 4 | 999.107 | 59.81 | 0.55 | 975.0 | 308.56 | 53 | 0x4 | 0.0077 | +0.000 | 0.000 |
| q14long | origoff | 8 | 1000.984 | 59.92 | 1.62 | 975.0 | 308.56 | 53 | 0x4 | 0.0088 | +0.000 | 0.000 |
| q14long | tg12 | 8 | 1008.950 | 60.40 | 2.31 | 997.5 | 308.51 | 53 | 0x4 | 0.0100 | +0.892 | 0.344 |

q14long combines the preceding two sets. The median
of measured rates is in the TOPS column. Change is
the ratio of sums versus origoff. Pair SE uses one
result for each forward and reverse order pair.
The workers returned identical digest buffers on all
33,554,432 units. On individual inputs tg12 led in
seven of eight comparisons and averaged +0.893%
with SE 0.266 percentage points. The other device
in mixed.md had eight wins and +1.050%. These results
support retaining the new mapping. They do not predict
a reliable 1% margin on ranked hardware.

### Full unmodified local-gpu benchmark

The device was the second H100 NVL above. This used
the release build from the compiler host, SHA-256
`76b2f9b659ba4aa5bfa2379d0cab549e393b8afe594791a40f7a061d89714c59`,
and the unmodified harness and local-gpu.json
copied from the checkout. The harness therefore
records nogit as the commit. The build used the
sandbox. At execution the development container
lacked nested bubblewrap. The harness applied
seccomp with process creation disabled. The
automatic AMX helper was enabled on the Xeon.
All trials used fresh workers. Development
tests during parts of the initial waits finished
before each benchmark worker began using CUDA.

```sh
set -euo pipefail
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
sha256sum --quiet -c harness14.sha256
echo "76b2f9b659ba4aa5bfa2379d0cab549e393b8afe594791a40f7a061d89714c59  tgval" | sha256sum -c -
date -u
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/tgval --out-dir "$out" --note 'Choose a weight layout at startup and multicast four-row groups through all full products'
date -u
```

All 512 conformance digests and all 1,032 audits
matched. The benchmark reported OK, overrides false,
official false. Each trial used 262,144 units. Each
measured initialization took 175.50 to 175.53 s.
The peak column is the percent of 1,670.5 TOPS.
Telemetry columns give per-trial means for clock
and power and a maximum for temperature.

| Trial | Phase | Seconds | TOPS | Peak % | MHz | W | Max °C | Mask | Cores |
|---|---|---:|---:|---:|---:|---:|---:|---|---:|
| 0 | warmup | 0.507234 | 1116.346 | 66.83 | 1488.75 | 184.99 | 42 | 0x4 | 1.3800 |
| 1 | measured | 0.507550 | 1115.651 | 66.79 | 1487.50 | 184.52 | 43 | 0x4 | 1.3792 |
| 2 | measured | 0.507963 | 1114.744 | 66.73 | 1450.00 | 182.13 | 44 | 0x4 | 1.3781 |
| 3 | measured | 0.507579 | 1115.587 | 66.78 | 1450.00 | 184.23 | 44 | 0x4 | 1.3988 |

Median 1,115.587 TOPS (66.78%), spread 0.0813%,
1,450 MHz, 184.23 W, 44 °C maximum and 1.3988
cores maximum. The ranked device uses a 400 W
limit, longer requests and a different CPU. Use
this run as a check of the actual worker protocol,
CPU usage and audited results on a second device.


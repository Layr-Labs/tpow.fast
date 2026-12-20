# Returning a panel early in the worker

## Before changes, 2026-12-19 UTC

The [overlap experiment](returntiming.md) removed nearly 1400 cycles from
each step of the main grid by returning storage after its transfer while
the previous group of multiplications is still being processed. The
uninstrumented changes in the first comparison included +0.690% with
thread 128 and +0.483% with thread 256. In contrast with [the first
product experiment](credits.md), the last shared request in the middle
products is 11 of 15, with four more transfers to follow before the next
row.

Try both positions in the full worker with unchanged code for the first
layer and the projection. Use the same logical step and parity as in the
actual loop. The early wait can come after either of the issuing
warpgroup's last two commits, but the only position tested here is after
both. Check SASS for the order and inspect the other functions for
changes. The potential gain is about 0.3% over the existing full worker on
this 310 W NVL. At higher operating frequency the relative gain could
differ. In particular check the loss observed on the [700 W
device](stationarysix.md) on the older code.

Compare full requested digest streams including nonaligned requests and
the upper index boundary, the direct execution under memcheck and the
ordinary graph execution at both CUDA versions. Use the untouched
benchmark for the complete developer profile on a candidate before
integration.

The seven repeated cases were all positive. Thread 160 gained 0.595% and
0.405% on two different inputs. Add that case as well. Test the direct
variant of the thread 256 worker separately under memcheck. Only change
the graph macro in that variant.

## Builds

m64a returns from thread 128, m64b from thread 256 and m64c from thread
160. m64d uses the source from b with TPOW_GRID_GRAPHS=0. All cases retain
the producer acquire before issuing step 14. Source SHA-256 for
tpow_solver.cu in that order, with d identical to b.

```
0320562c8ba8e01a9c0a81cc6bc2e203362c3c94a9d2653555df2120ef289550
f3eab1fac574c6f9ed2551ed2959d87eadd949408337efa9d822364b387e5241
6629608adcaff53a66c5986e1e62ffde053348b9ea2284b102d10233308ea802
```

All header files and amx.cpp were copied from the preceding worker. For
the CUDA 13.4.92 builds use the commands in
[combinedpair.md](combinedpair.md), adding `-DTPOW_GRID_GRAPHS=0` only for
m64d. For the CUDA 12.8.93 builds in an automatic sandbox use the
following loop.

```
for letter in a b c; do
    f="$tmp/work134/m64$letter"
    TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$f" sm_90a "$tmp/bin134/m128${letter}64"
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$f" tests/vectors/tpow-v1.json 2
done
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check53.cpp -o check64 && ./check64
```

All three host tests passed, including both digest vectors. The previous
row coverage check passed again on 35 layouts, 1182720 tiles, 18923520
transfers and 5376000 peer checks. See [returntiming.md](returntiming.md)
for the additional dependency checks.

`cuobjdump --dump-resource-usage "$f"` and `cuobjdump -sass "$f"` showed no local or stack storage. Comparing all 36 functions' encoded words against mfixed50 on CUDA 13.4.92, or m128f50 on 12.8.93, found a difference only in middle::together. m64d has the same 36 instruction streams as m64b. The cooperative kernels had 160 registers with 13.4.92 and 161 with 12.8.93. All have 32 static IGMMA, six WARPGROUP.DEPBAR and two REDG.E.ADD.STRONG.GPU. One phase check comes 12 instructions before the return, followed by the proxy fence, CTA and GPU barriers and the reduction. The next tensor wait is seven instructions after the return with 13.4.92 and eight with 12.8.93. There were no C751 warnings or suspected uniform-register overlaps in the middle kernel.

## Whole-worker comparison

H100 NVL at the provider default of 310 W, driver 595.112.07, EPYC 9374F.
Development runs, no clock or power changes. The first run used fdb2f20,
CUDA 13.4.92, sm_90a and the command below. KAT passed before both
measured requests. Median 990.862 TOPS, 59.32% of nominal, spread 0.321%,
975 MHz, 308.47 W, 49 C maximum, mask 0x4, 0.0088 CPU cores maximum.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
REPLAY=1 timeout -k3 254 python3 -u /workspace/scope/bounds35.py ready43 m128f50 m128a64 m128b64 m128c64 mctrl50 mfixed50 m64a m64b m64c
RAYON_NUM_THREADS=5 ./ref35 <q64bounds.samples
```

All ten workers passed 512 KATs. On 53 requests with 47 distinct seeds,
including nine ending at the upper limit, the entire digest streams
agreed, 7939172 units per worker. The independent Rust implementation
matched all 192 selected outputs over 31 seeds. The direct worker passed
the following separate test. Its stdout matched mctrl50, 1216542 bytes
including the protocol response. Memcheck reported zero errors.

```
python3 - <<'PY' > request
import secrets
print("PARAMS d=4096 L=4 e=64 h=32 m=16")
for n in [12672,12673,50688]:
 print("RUN",secrets.token_hex(32),(1<<59)-n,n)
PY
timeout -k2 20 /workspace/bin/mctrl50 <request >control
wc -c control
cat > call.py <<'PY'
import os,subprocess
from pathlib import Path
for f in ['m64d']:
 print('start',f,flush=True)
 a=subprocess.run(['/workspace/bin/'+f],input=Path("request").read_bytes(),stdout=subprocess.PIPE,timeout=23)
 print(f,a.returncode,len(a.stdout),flush=True)
 assert a.returncode==0 and a.stdout==Path("control").read_bytes()
PY
timeout -k2 32 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --target-processes all --error-exitcode 55 python3 -u call.py
```

The three CUDA 12.8.93 builds separately passed the unmodified local-gpu
profile with 512 public tests and 1032 audited units each. The 310 W
remote development harness ran without a sandbox and used no CLI
overrides. The binary SHA-256 values in run.json agreed with the
auto-sandbox build outputs. One warm-up and three measured calls of 262144
units each. Timing and clock on these short trials differ from the longer
worker tests. All results unofficial.

```
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
for letter in b a c; do
    out="/tmp/tpow-jobs/q64cert$letter/local-gpu"
    ./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/m128${letter}64 --out-dir "$out" --note 'Check the early buffer return after the step 10 commits in the middle layers'
done
```

| Worker | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| m128b64 | 1098.786 | 65.78 | 0.713 | 1462.50 | 204.39 | 61 | 0x4 | 0.0000 |
| m128a64 | 1100.018 | 65.85 | 0.129 | 1491.25 | 203.85 | 58 | 0x4 | 0.0000 |
| m128c64 | 1101.348 | 65.93 | 0.239 | 1460.00 | 201.45 | 56 | 0x4 | 0.0389 |

Six mirrored pairs of five workers in rotating and reverse order for each
of the following comparisons. Input range, seed and digest hash match in
every trial of each comparison. As in [combinedpair.md](combinedpair.md),
changes relative to the first worker are the mean over the paired sums, in
percent. SE is standard error in percentage points and wins count the
positive pairs.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 175 python3 -u /workspace/mirror.py mctrl50 mfixed50 m64a m64b m64c
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 175 python3 -u /workspace/mirror.py ready43 m128f50 m128a64 m128b64 m128c64
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q64timed | mctrl50 | 12 | 1002.165 | 59.99 | 1.622 | 997.50 | 308.41 | 63 | 0x4 | 0.0137 | +0.000 | 0.000 | 0/6 |
| q64timed | mfixed50 | 12 | 1006.848 | 60.27 | 0.723 | 1035.00 | 308.25 | 63 | 0x4 | 0.0138 | +0.684 | 0.108 | 6/6 |
| q64timed | m64a | 12 | 1008.393 | 60.36 | 1.204 | 1020.00 | 308.25 | 63 | 0x4 | 0.0138 | +0.854 | 0.148 | 6/6 |
| q64timed | m64b | 12 | 1007.176 | 60.29 | 1.741 | 1020.00 | 308.45 | 63 | 0x4 | 0.0138 | +0.574 | 0.162 | 5/6 |
| q64timed | m64c | 12 | 1004.371 | 60.12 | 2.274 | 1012.50 | 308.50 | 63 | 0x4 | 0.0138 | +0.293 | 0.194 | 4/6 |
| q64timedb | ready43 | 12 | 1006.269 | 60.24 | 2.846 | 997.50 | 308.43 | 62 | 0x4 | 0.0138 | +0.000 | 0.000 | 0/6 |
| q64timedb | m128f50 | 12 | 1001.933 | 59.98 | 2.057 | 1020.00 | 308.34 | 62 | 0x4 | 0.0138 | +0.095 | 0.205 | 3/6 |
| q64timedb | m128a64 | 12 | 1010.638 | 60.50 | 1.889 | 1020.00 | 308.25 | 62 | 0x4 | 0.0093 | +0.642 | 0.285 | 4/6 |
| q64timedb | m128b64 | 12 | 1009.377 | 60.42 | 2.347 | 1020.00 | 308.27 | 62 | 0x4 | 0.0140 | +0.526 | 0.270 | 4/6 |
| q64timedb | m128c64 | 12 | 1010.301 | 60.48 | 2.261 | 1020.00 | 308.30 | 62 | 0x4 | 0.0138 | +0.596 | 0.178 | 5/6 |

Against the buffered worker mfixed50, m64a gained 0.168%, SE 0.076, on
CUDA 13.4.92. The changes from b and c were -0.110%, SE 0.130, and
-0.389%, SE 0.159. On CUDA 12.8.93, using m128f50 as the reference, a
gained 0.546%, SE 0.104. The other two builds gained 0.430%, SE 0.134, and
0.501%, SE 0.132. Each build on 12.8 won all six pairs against the
buffered control. There is one consistent choice on this board, a. Check
the same 12.8.93 binaries at higher clocks before deciding whether to keep
the change.

## Higher clock comparison

On the second device use the same five CUDA 12.8.93 binaries with the
standard host assist. H100 80GB HBM3 at its 700 W default, driver
595.112.07 and Xeon Platinum 8480+. Different board, power and CPU from
the ranked system. First measured fdb2f20 on CUDA 13.4.92, sm_90a with the
orig command below. KAT passed and the median of two trials was 1660.998
TOPS, 83.93% of 1979 peak, 0.145% spread, 1616.25 MHz, 698.49 W, 66 C
maximum, mask 0x4, 1.7367 CPU cores maximum.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
REPS=8 UNITS=1013760 WARM=0 GATE=78 timeout -k2 198 python3 -u /workspace/mirror.py ready43 m128f50 m128a64 m128b64 m128c64
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q64sx | ready43 | 16 | 1643.909 | 83.07 | 1.555 | 1612.50 | 693.82 | 75 | 0x4 | 1.6171 | +0.000 | 0.000 | 0/8 |
| q64sx | m128f50 | 16 | 1618.503 | 81.78 | 1.908 | 1620.00 | 695.88 | 75 | 0x4 | 1.6220 | -1.446 | 0.119 | 0/8 |
| q64sx | m128a64 | 16 | 1630.885 | 82.41 | 1.235 | 1620.00 | 696.30 | 75 | 0x4 | 1.6295 | -0.686 | 0.088 | 0/8 |
| q64sx | m128b64 | 16 | 1633.515 | 82.54 | 1.768 | 1605.00 | 695.68 | 75 | 0x4 | 1.6210 | -0.736 | 0.093 | 0/8 |
| q64sx | m128c64 | 16 | 1634.373 | 82.59 | 1.204 | 1616.25 | 694.22 | 75 | 0x4 | 1.6255 | -0.554 | 0.071 | 0/8 |

The time saved by returning the buffer earlier was larger at the higher
clock. Relative to m128f50 the gains were 0.772%, SE 0.120, for a, 0.721%,
SE 0.133 for b and 0.907%, SE 0.092, for c. But the loss of the original
buffered worker against ready43 on the SXM was large enough to outweigh
those improvements. All buffered versions lost each of eight pairs to
ready43 on that device. The overall difference between m128a64 and ready43
on the target NVL at 400 W remains unknown. The clock field from the
harness includes samples during the CPU accounting and protocol checks
after the time of the last byte. It cannot provide a reliable
interpolation.

Keep the thread 128 return as the control for future buffered experiments.
It saves time compared with the existing buffered worker at both clocks,
while showing the best result on the 310 W NVL with both compilers.
Compare that control against other buffer sizes in
[returnlength.md](returnlength.md). None of these full-worker results
supports another ranked attempt by itself.

## Checked source

Only tpow_solver.cu from m64a was needed for this update. The other files
matched. The following commands passed.

```
python3 tools/check-repo.py
TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 2
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/return64-sm90a
git diff --check
```

The sandboxed build's SHA-256 was
83d9207dbc240ae2030b1b08b8d12ce15bbf06622e5580d4b466a5a0794929a4. Its
binary differed from m128a64, whose SHA-256 was
8a490595937c768f0c9260327551f379059586544a18deedaa07d7e6cbec7aac. The
encoded device instructions of all 36 kernels matched m128a64 exactly,
again with 161 registers in the combined kernel and no local storage.

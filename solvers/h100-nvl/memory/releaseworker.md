# Release after the next multiply, in the complete worker

## Before changes, 2026-12-19 UTC

The [new release position](latepublish.md) reduced the cycle cost per
interior step by 648 to 687 on three instrumented implementations. In the
first longer comparison delayed publication variants d, h and p gained
0.525%, 0.394% and 0.371% over cr62a2 on the pair. Test these at the
worker boundary. The control is the [earlier return
worker](returnworker.md) and ready43 is the earlier submitted version for
comparison. Expect 0.2% on the worker if these gains persist, with several
important sources of uncertainty including differences at higher clock
rates.

Use only the buffered middle layer path, leaving prefix, side, tail, first
layer and projection unchanged. Duty in all three working groups, one
notification from each for d and p. For h the whole block meets at a
numbered barrier and one leader sends the notification. Every publication
is to the previous iteration's row counter, except the last, which still
occurs after committing the final store. Keep the 16 return notifications
with the same extra check on slot 1 and the same wait at request 14. Check
both compiler versions, the independent samples, full streams and stock
local-gpu profile before any worker change.

The last repeat showed the largest gain of +0.527%, SE 0.075, for lp69a7.
Include this version, which places both the warpgroup barrier and the
release during the first multiply of the next row. Retain the current
thread 128 for the return with a7, d and h. Use thread 256 with p.

For the memory checker use direct launches with TPOW_GRID_GRAPHS=0 on the
different notification counts, a and h. Do not retain any diagnostic or
counters from development. Use the same host checks as in the early return
test and add a full enumeration of when credits apply for these four
cases.

## Checks before GPU tests

The four workers differ only in tpow_solver.cu. Source and CUDA 12.8.93
binary SHA-256 values follow.

```
d8f989035fc685102309db51d6f415f2a98625171b9832fae05f444629ded2bd  m70a/tpow_solver.cu
eb6775d0c53680640f4d0853ba549ba13b0af5f8fc30baa917d7c708dff6ce3f  m70d/tpow_solver.cu
0cb6ef85ca4a80dc88ec5c35bd26059e294d0e579145e583c3ade20d6a91d69f  m70h/tpow_solver.cu
1c62211c3975e826ef2d466e988565a44e070a0227e2ea18ccf6c5cc3bbade37  m70p/tpow_solver.cu
d2f8d9e5c8c1a0060fcc278458de2825aba2f445f8b7ff1d32facdc0a5e30eb6  m128a70
334b5de6f9b4667a56fa8f4e82fd7ba0a17394f2f3ae9d6363d2cb8e79fdd617  m128d70
75a79c2f981eb4fe1456d72834e52e1c10525e8ffd13b91bcc373b479cac1130  m128h70
fd8e241e0a3ac34fd13b494cd1af3596610f92eb38be95f84c0caf2925afc19f  m128p70
```

Build the 13.4.92 binaries as in [combinedpair.md](combinedpair.md). Use
-DTPOW_GRID_GRAPHS=0 only for the two direct launches m70ax and m70hx,
built from m70a and m70h respectively. For CUDA 12.8.93 and the host
checks use the following commands.

```
export TPOW_BUILD_SANDBOX=auto
for l in a p d h; do
    f="$tmp/work134/m70$l"
    tools/build-solver.sh "$f" sm_90a "$tmp/bin134/m128${l}70"
    tools/run-host-test.sh "$f" tests/vectors/tpow-v1.json 2
done
cd "$tmp/work134"
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" links70.cpp -o links70 && ./links70
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check53.cpp -o check70 && ./check70
```

All four passed both host digest vectors. A graph for order 0124356
covered the 198 producer and 200 consumer iterations with requests, peer
arrivals, commits, deferred completions, publication and returns. Each
variant sorted without cycles. The four graphs together contained 24371200
nodes and 48533536 edges. A separate count for all 35 orders and four
variants checked 3326400 publications and 1330560 returns. The geometry
test passed on 1182720 tiles with 18923520 transfers and 5376000 peer
checks.

Using cuobjdump as in [returnworker.md](returnworker.md), only
middle::together changed among the 36 encoded GPU functions on each
compiler. Both direct versions matched all GPU instructions of their graph
counterparts. That kernel uses 160 registers with CUDA 12.8.93 except for
d with 161. CUDA 13.4.92 uses 161 except for h with 159. Each has 32
static IGMMA, six WARPGROUP.DEPBAR and three REDG, including the final
publication. No C751 warnings, stack, local storage or flagged
uniform-register conflicts in the polling loops.

## NVL development tests

NVIDIA H100 NVL at the provider default of 310 W, driver 595.112.07, Xeon
Platinum 8452Y. No clock or power adjustments. Started with fdb2f20 built
for sm_90a with CUDA 13.4.92. It passed the KAT. Two measurements gave
1015.929 and 1020.805 TOPS, median 1018.367 or 60.96% of nominal, spread
0.479%, 997.50 MHz, 308.45 W, 43 C maximum, mask 0x4, maximum 1.7419
cores.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
REPLAY=1 timeout -k3 324 python3 -u /workspace/scope/bounds35.py ready43 m128a64 m128a70 m128p70 m128d70 m128h70 mctrl50 m64a m70a m70p m70d m70h
RAYON_NUM_THREADS=5 ./ref35 <q70bounds.samples
```

All twelve workers passed 512 KATs. Complete outputs agreed for 53 calls
over 47 distinct seeds, 7939172 units per worker. Nine calls ended at the
limit. The earlier full trial replay matched its known hash and sampled
digest. Independent Rust outputs matched on 192 distinct units over 31
seeds. For each of the two direct workers the following check gave 1216542
matching bytes including the protocol response and zero memcheck errors.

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
for f in ['m70ax','m70hx']:
 print('start',f,flush=True)
 a=subprocess.run(['/workspace/bin/'+f],input=Path("request").read_bytes(),stdout=subprocess.PIPE,timeout=23)
 print(f,a.returncode,len(a.stdout),flush=True)
 assert a.returncode==0 and a.stdout==Path("control").read_bytes()
PY
timeout -k2 62 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --target-processes all --error-exitcode 55 python3 -u call.py
```

All four CUDA 12.8.93 builds passed the stock local-gpu profile on this
board with 512 conformance checks, 1032 audited units, zero failures and
no overrides. One warm-up and three measured trials per worker, 262144
units each. These are short unofficial development runs without the outer
sandbox. Compared the solver hash in each run.json to the corresponding
build above. The last column gives the maximum initialization time in
seconds.

```
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
for k in h d p a; do
    out="/tmp/tpow-jobs/q70cert$k/local-gpu"
    ./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/m128${k}70 --out-dir "$out" --note 'Check the writer signal during the next tile in the middle layers'
done
```

| Worker | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Init s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| m128h70 | 1115.944 | 66.80 | 0.234 | 1462.50 | 192.44 | 50 | 0x4 | 1.3812 | 0.462 |
| m128d70 | 1129.886 | 67.64 | 0.405 | 1495.00 | 193.12 | 47 | 0x4 | 1.3768 | 0.433 |
| m128p70 | 1130.114 | 67.65 | 0.131 | 1481.25 | 193.19 | 46 | 0x4 | 1.3783 | 0.447 |
| m128a70 | 1125.821 | 67.39 | 1.086 | 1481.25 | 192.96 | 44 | 0x4 | 1.3994 | 0.524 |

## Paired timing

Six pairs in rotating forward and reverse order with two different seeds
in each pair. The workers in each individual trial received identical
inputs and produced matching digest streams. The change column uses the
mean ratio of paired sums, in percent relative to the first worker. SE is
the standard error in percentage points. The builds in q70timed use CUDA
13.4.92, those in q70timedb use CUDA 12.8.93. All include the same
optional AMX helper.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 225 python3 -u /workspace/mirror.py mctrl50 m64a m70a m70p m70d m70h
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 225 python3 -u /workspace/mirror.py ready43 m128a64 m128a70 m128p70 m128d70 m128h70
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q70timed | mctrl50 | 12 | 1037.257 | 62.09 | 2.547 | 1023.75 | 307.68 | 54 | 0x4 | 1.6089 | +0.000 | 0.000 | 0/6 |
| q70timed | m64a | 12 | 1039.019 | 62.20 | 2.617 | 1042.50 | 307.74 | 54 | 0x4 | 1.6169 | +0.241 | 0.087 | 5/6 |
| q70timed | m70a | 12 | 1043.037 | 62.44 | 3.397 | 1035.00 | 307.82 | 55 | 0x4 | 1.6166 | +0.342 | 0.136 | 5/6 |
| q70timed | m70p | 12 | 1038.635 | 62.18 | 2.554 | 1023.75 | 307.99 | 55 | 0x4 | 1.6100 | +0.357 | 0.075 | 6/6 |
| q70timed | m70d | 12 | 1036.909 | 62.07 | 2.498 | 1031.25 | 307.78 | 54 | 0x4 | 1.6128 | +0.253 | 0.120 | 5/6 |
| q70timed | m70h | 12 | 1037.490 | 62.11 | 2.343 | 1035.00 | 307.81 | 54 | 0x4 | 1.6094 | +0.379 | 0.111 | 6/6 |
| q70timedb | ready43 | 12 | 1033.669 | 61.88 | 2.312 | 1035.00 | 307.86 | 55 | 0x4 | 1.6120 | +0.000 | 0.000 | 0/6 |
| q70timedb | m128a64 | 12 | 1040.429 | 62.28 | 0.854 | 1050.00 | 307.69 | 55 | 0x4 | 1.6083 | +0.683 | 0.215 | 6/6 |
| q70timedb | m128a70 | 12 | 1040.967 | 62.31 | 1.240 | 1038.75 | 307.83 | 55 | 0x4 | 1.6156 | +0.697 | 0.232 | 6/6 |
| q70timedb | m128p70 | 12 | 1039.174 | 62.21 | 0.853 | 1046.25 | 307.61 | 55 | 0x4 | 1.6135 | +0.631 | 0.226 | 6/6 |
| q70timedb | m128d70 | 12 | 1040.400 | 62.28 | 1.304 | 1042.50 | 307.91 | 55 | 0x4 | 1.6187 | +0.664 | 0.204 | 6/6 |
| q70timedb | m128h70 | 12 | 1039.354 | 62.22 | 1.215 | 1035.00 | 307.66 | 55 | 0x4 | 1.6126 | +0.601 | 0.236 | 5/6 |

The same timings compared with the earlier return worker.

| Test | Worker | Reference | Change % | SE | Wins |
|---|---|---|---:|---:|---:|
| q70timed | m70a | m64a | +0.101 | 0.105 | 4/6 |
| q70timed | m70p | m64a | +0.116 | 0.068 | 4/6 |
| q70timed | m70d | m64a | +0.012 | 0.140 | 4/6 |
| q70timed | m70h | m64a | +0.138 | 0.152 | 3/6 |
| q70timedb | m128a70 | m128a64 | +0.014 | 0.104 | 4/6 |
| q70timedb | m128p70 | m128a64 | -0.052 | 0.089 | 3/6 |
| q70timedb | m128d70 | m128a64 | -0.018 | 0.134 | 2/6 |
| q70timedb | m128h70 | m128a64 | -0.082 | 0.112 | 1/6 |

The largest gain over the earlier return worker in the CUDA 13.4.92 group
was 0.138%, SE 0.152, for h. In the 12.8.93 comparison the best was a at
0.014%, SE 0.104. The evidence on this NVL does not establish an
additional gain over the existing worker. Check a higher-clock device
before a decision.

## Clock sensitivity

H100 SXM 80 GB at its default 700 W, 595.112.13, Xeon Platinum 8480+. No
clock or power changes. Development rates for all rows in this section use
1979 TOPS as peak. Started with fdb2f20 built with CUDA 13.4.92, using the
same baseline procedure and KAT. This is a different device from the
ranked NVL.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 59 python3 -u /workspace/mirror.py orig
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q73sctl | orig | 2 | 1686.265 | 85.21 | 0.525 | 1657.50 | 698.49 | 65 | 0x4 | 1.7374 | +0.000 | 0.000 | 0/1 |

Used the same 16 requests for all eleven CUDA 12.8.93 builds in eight
forward and reverse pairs. Added the [final pair
workers](projectionworker.md) to compare both placements on the same
board. In all cases matched the KAT and the complete digest streams across
workers. The AMX path is common to the builds.

```
REPS=8 UNITS=1013760 WARM=0 GATE=78 timeout -k2 338 python3 -u /workspace/mirror.py ready43 m128a64 m128a70 m128p70 m128d70 m128h70 p56128a p128c73 p128a73 p128d73 p128h73
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q7073sx | ready43 | 16 | 1675.635 | 84.67 | 0.875 | 1646.25 | 694.34 | 74 | 0x4 | 1.6201 | +0.000 | 0.000 | 0/8 |
| q7073sx | m128a64 | 16 | 1660.766 | 83.92 | 0.673 | 1635.00 | 696.16 | 75 | 0x4 | 1.6113 | -0.818 | 0.042 | 0/8 |
| q7073sx | m128a70 | 16 | 1666.451 | 84.21 | 1.021 | 1650.00 | 694.93 | 74 | 0x4 | 1.6130 | -0.498 | 0.069 | 0/8 |
| q7073sx | m128p70 | 16 | 1665.889 | 84.18 | 1.420 | 1650.00 | 695.49 | 74 | 0x4 | 1.6474 | -0.494 | 0.104 | 0/8 |
| q7073sx | m128d70 | 16 | 1667.516 | 84.26 | 1.477 | 1646.25 | 696.06 | 74 | 0x4 | 1.6273 | -0.444 | 0.092 | 0/8 |
| q7073sx | m128h70 | 16 | 1665.119 | 84.14 | 1.675 | 1650.00 | 694.63 | 73 | 0x4 | 1.6203 | -0.533 | 0.076 | 0/8 |
| q7073sx | p56128a | 16 | 1642.252 | 82.98 | 1.471 | 1665.00 | 693.38 | 74 | 0x4 | 1.6298 | -1.956 | 0.068 | 0/8 |
| q7073sx | p128c73 | 16 | 1658.387 | 83.80 | 1.181 | 1650.00 | 692.98 | 74 | 0x4 | 1.6219 | -0.982 | 0.075 | 0/8 |
| q7073sx | p128a73 | 16 | 1663.688 | 84.07 | 0.993 | 1646.25 | 693.55 | 74 | 0x4 | 1.6229 | -0.645 | 0.077 | 0/8 |
| q7073sx | p128d73 | 16 | 1666.254 | 84.20 | 1.359 | 1650.00 | 693.81 | 74 | 0x4 | 1.6302 | -0.572 | 0.090 | 0/8 |
| q7073sx | p128h73 | 16 | 1666.382 | 84.20 | 0.829 | 1650.00 | 694.61 | 74 | 0x4 | 1.6316 | -0.461 | 0.061 | 0/8 |

| Worker | Reference | Change % | SE | Wins |
|---|---|---:|---:|---:|
| m128a70 | m128a64 | +0.323 | 0.051 | 8/8 |
| m128p70 | m128a64 | +0.326 | 0.103 | 7/8 |
| m128d70 | m128a64 | +0.377 | 0.069 | 8/8 |
| m128h70 | m128a64 | +0.288 | 0.091 | 7/8 |
| p128c73 | m128a64 | -0.165 | 0.055 | 1/8 |
| p128a73 | m128a64 | +0.175 | 0.063 | 6/8 |
| p128d73 | m128a64 | +0.248 | 0.084 | 7/8 |
| p128h73 | m128a64 | +0.360 | 0.056 | 8/8 |
| p128c73 | p56128a | +0.993 | 0.073 | 8/8 |
| p128a73 | p56128a | +1.337 | 0.074 | 8/8 |
| p128d73 | p56128a | +1.411 | 0.068 | 8/8 |
| p128h73 | p56128a | +1.525 | 0.055 | 8/8 |

## Repeat and verdict

The second 310 W NVL check in [projectionworker.md](projectionworker.md)
included ready43, m128a64 and m128a70 across twelve common fresh inputs
with CUDA 12.8.93. Here the a version won six of six mirrored pairs
against ready43, mean +0.466%, SE 0.198. It also won five of six against
m128a64 at +0.130%, SE 0.094.

Keep a in the middle pair. The two 310 W comparisons alone are
inconclusive against the earlier return, but the improvement in step time
from the separate probes and all eight gains in the direct comparison at
higher clocks support the same change. The earlier barrier in d did well
on SXM, too. Its small advantage there did not repeat on NVL. All of these
remain slower than ready43 on the SXM. There is no 400 W measurement for
the new version, and these development gains are too small to support
another submission.

## Staged worker

```
python3 tools/check-repo.py
export TPOW_BUILD_SANDBOX=auto
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 2
tools/build-solver.sh solvers/h100-nvl sm_90a build/release70-sm90a
```

All passed. The staged CUDA source hash matched m70a. Rechecked the bwrap
and seccomp build with CUDA 12.8.93. All 36 sets of GPU instruction words
matched m128a70. The full executable had a different hash,
6935cf56987112dfe40195a83730dc1d5a723726ea34f8fb1a0aed8672da3aa7. On the
second NVL ran this exact file as r70stage, checked its digest against
run.json and verified another 512 conformance checks, 1032 audited units
and zero failures in the same local-gpu profile and environment as above.

```
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
sha256sum --quiet -c work70stage.sha256
echo "6935cf56987112dfe40195a83730dc1d5a723726ea34f8fb1a0aed8672da3aa7  r70stage" | sha256sum -c -
date -u
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/r70stage --out-dir "$out" --note 'Check the writer signal during the next tile in the middle layers'
```

| Worker | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Init s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| r70stage | 1105.644 | 66.19 | 0.512 | 1483.75 | 201.65 | 54 | 0x4 | 1.3668 | 0.468 |

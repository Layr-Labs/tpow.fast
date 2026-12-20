# Moving the shared pair downstream after the return change

## Rationale before changes, 2026-12-19 UTC

The first [projection timing](projectionrelease.md) on the Xeon 8452Y
board found a gain of 1.507% over the two independent products. The
corresponding change in the [worker with a middle pair](releaseworker.md)
was 0.697% over the four ordinary products using CUDA 12.8.93. A worker
that couples the last two products instead of the middle ones may be close
to that. Check whether its speed holds up at higher clocks. A gain of 0.2
to 0.4% over the middle pair would warrant testing in combination with
changes to the first two layers. Keep the two activation buffers exactly
as in [lastpair.md](lastpair.md). Use the same controls, including p56128a
before either change, and the previous worker with the early return on
step 10. For these tests isolate projection before any other change.

## Builds and checks

Workers a, c, d and h correspond to the same letters in
[projectionrelease.md](projectionrelease.md). All hold the last shared
input slot until the projection has taken its copy. The layout, including
the side group, is the one already tested as p56main. Source and CUDA
12.8.93 build SHA-256 values follow.

```
b665c6536d2f7296ce7cb2541d7e4bca6aeac7b2f4623547afe2818fa03054a8  p73a/tpow_solver.cu
19893e7e7ecc7f0e8ec8555df822560783d2ba1a50e4ab7f684e26366d2fa012  p73c/tpow_solver.cu
e41f09fd863631c56b06fe3f2f0980e31d202be27fda08147f5cce4b588ceb3c  p73d/tpow_solver.cu
867af036a600615d416c22b7f25917df5f1b93b227c72b637e4089332d3a0d72  p73h/tpow_solver.cu
e1a577cf8083e935e5b575736b1ff954ade28fd1263f3bbded63a099ca045014  p73c/projected_pair.cuh
658cbaef2884c0c42b82b76cf07f8f0c257a3f5beec0f4d06e3990874e5dd791  p128a73
93ff333c89a92825ba8e7de6148a04ab99a23300cb98d7f4eaab200e62db4945  p128c73
9fe12a894cf905d2bdc548b3da6cd69bcee156fa88bcf2bc58c9d340f540d0dd  p128d73
334696192cbfeb6bf9193b3b0cd6d2de6101a9974585ae51a3cc1ae438f61ed9  p128h73
```

As in [lastpair.md](lastpair.md), build with CUDA 13.4.92, sm_90a and the
same include paths for the nvcc command. Add -DTPOW_GRID_GRAPHS=0 for
p73cx and p73hx. For the other builds and host verification use the
commands below.

```
export TPOW_BUILD_SANDBOX=auto
for l in a c d h; do
    f="$tmp/work134/p73$l"
    tools/build-solver.sh "$f" sm_90a "$tmp/bin134/p128${l}73"
    tools/run-host-test.sh "$f" tests/vectors/tpow-v1.json 2
done
cd "$tmp/work134"
g++ -std=c++17 -Wall -Wextra -O3 -Ip73c check56.cpp -o check73 && ./check73
```

The host tests passed for all four pairs of digests. The header matched
p56main byte for byte in all four copies. The geometry test passed all 35
layouts, 1182720 tiles, 18923520 transfers and 5376000 peer checks. See
[the projection probes](projectionrelease.md) for the corresponding graph
check.

Compared encoded words from cuobjdump -sass for all 39 GPU functions on
each compiler. Only projected::together changed relative to the earlier
projected worker. In each direct build all 39 instruction streams matched
its graph-enabled counterpart. On CUDA 13.4.92, versions c and d use 158
registers, a and h use 159. CUDA 12.8.93 uses the same counts except 160
for c. Each version of the cooperative kernel has 40 static IGMMA and
eight WARPGROUP.DEPBAR. No C751 warnings, stack, local storage or flagged
uniform-register overlap in any of the six polling loops.

## NVL and SXM checks

For the additional test at 700 W with CUDA 12.8.93 see q7073sx in
[releaseworker.md](releaseworker.md). All four beat p56128a, with h
gaining 1.525%, SE 0.055. The h worker still trailed ready43 by 0.461%.

The second board was an NVIDIA H100 NVL at the default 310 W on a Xeon
Platinum 8452Y, driver 595.112.07. First measured fdb2f20 built for sm_90a
with CUDA 13.4.92. It passed the KAT. Two measurements gave 999.705 and
999.658 TOPS, median 999.682, 59.84% of nominal, spread 0.005%, 967.50
MHz, 308.53 W, 45 C maximum, mask 0x4, maximum 1.7423 cores. No clock or
power adjustments.

```
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
REPLAY=1 timeout -k3 566 python3 -u /workspace/scope/bounds35.py ready43 m128a64 p56128a p128c73 p128a73 p128d73 p128h73 m128a70 o128a74 o128h74 o128l74 o128n74 mctrl50 m64a p56main p73c p73a p73d p73h m70a o74ah o74hh o74lh
RAYON_NUM_THREADS=5 ./ref35 <q74bounds.samples
```

All 23 workers including the [combined pairs](twobuffers.md) passed 512
KATs. Complete streams agreed across 53 calls over 47 distinct seeds,
7939172 units per worker. Nine ended at the limit. The earlier full trial
replay matched its known hash. Independent Rust output matched on 192
distinct units over 31 seeds. Each of the two direct workers gave 1216542
matching bytes including the protocol response and zero memcheck errors in
this check.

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
for f in ['p73cx','p73hx']:
 print('start',f,flush=True)
 a=subprocess.run(['/workspace/bin/'+f],input=Path("request").read_bytes(),stdout=subprocess.PIPE,timeout=23)
 print(f,a.returncode,len(a.stdout),flush=True)
 assert a.returncode==0 and a.stdout==Path("control").read_bytes()
PY
timeout -k2 62 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --target-processes all --error-exitcode 55 python3 -u call.py
```

Each CUDA 12.8.93 build below passed the unmodified local-gpu profile on
the 310 W NVL with one warm-up, three measured trials, 262144 units each,
512 conformance checks, 1032 audited units, zero failures and no
overrides. The outer sandbox was unavailable on this rental. The worker
filter was active. Compared the solver digest for each run.json to its
local build. Last column is maximum initialization time in seconds. These
are unofficial short runs.

```
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
for k in h a c d;do
    out="/tmp/tpow-jobs/q73cert$k/local-gpu"
    ./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/p128${k}73 --out-dir "$out" --note 'Overlap storage release in the two products before final projection'
done
```

| Worker | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Init s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| p128a73 | 1118.843 | 66.98 | 0.202 | 1472.50 | 198.64 | 50 | 0x4 | 1.3839 | 0.459 |
| p128c73 | 1113.090 | 66.63 | 0.422 | 1467.50 | 196.25 | 48 | 0x4 | 1.3954 | 0.451 |
| p128d73 | 1121.262 | 67.12 | 0.600 | 1486.25 | 195.96 | 47 | 0x4 | 1.3879 | 0.465 |
| p128h73 | 1115.671 | 66.79 | 0.214 | 1475.00 | 201.39 | 52 | 0x4 | 1.3809 | 0.469 |

## Sustained NVL timing

Measured six pairs, rotating the order then reversing it on a second seed.
For each of twelve fresh inputs per compiler all complete digest streams
matched. The reference for the first table is ready43 under CUDA 12.8.93
(q74timedb), and mctrl50 under CUDA 13.4.92 (q74timed). The latter is the
independent product control for that compiler. The signed change uses the
mean ratio of paired sums. SE gives its standard error in percentage
points. All measurements include the optional AMX suffix on this CPU. Both
series include the combined builds in [twobuffers.md](twobuffers.md).

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 426 python3 -u /workspace/mirror.py ready43 m128a64 p56128a p128c73 p128a73 p128d73 p128h73 m128a70 o128a74 o128h74 o128l74 o128n74
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 400 python3 -u /workspace/mirror.py mctrl50 m64a p56main p73c p73a p73d p73h m70a o74ah o74hh o74lh
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q74timedb | ready43 | 12 | 1008.966 | 60.40 | 2.724 | 975.00 | 308.16 | 58 | 0x4 | 1.6099 | +0.000 | 0.000 | 0/6 |
| q74timedb | m128a64 | 12 | 1012.247 | 60.60 | 2.831 | 997.50 | 308.04 | 57 | 0x4 | 1.6089 | +0.337 | 0.238 | 4/6 |
| q74timedb | p56128a | 12 | 1015.879 | 60.81 | 3.337 | 1020.00 | 308.14 | 58 | 0x4 | 1.6097 | +0.687 | 0.224 | 6/6 |
| q74timedb | p128c73 | 12 | 1015.026 | 60.76 | 3.465 | 1001.25 | 308.33 | 58 | 0x4 | 1.6163 | +0.536 | 0.246 | 6/6 |
| q74timedb | p128a73 | 12 | 1013.784 | 60.69 | 3.034 | 997.50 | 308.44 | 58 | 0x4 | 1.6232 | +0.447 | 0.155 | 5/6 |
| q74timedb | p128d73 | 12 | 1013.263 | 60.66 | 2.183 | 990.00 | 308.20 | 58 | 0x4 | 1.6201 | +0.464 | 0.208 | 5/6 |
| q74timedb | p128h73 | 12 | 1013.537 | 60.67 | 2.418 | 1005.00 | 308.23 | 58 | 0x4 | 1.6122 | +0.637 | 0.146 | 6/6 |
| q74timedb | m128a70 | 12 | 1012.839 | 60.63 | 2.134 | 997.50 | 308.37 | 58 | 0x4 | 1.6068 | +0.466 | 0.198 | 6/6 |
| q74timedb | o128a74 | 12 | 1009.136 | 60.41 | 1.800 | 1005.00 | 308.10 | 58 | 0x4 | 1.6140 | +0.121 | 0.184 | 4/6 |
| q74timedb | o128h74 | 12 | 1007.915 | 60.34 | 1.386 | 1005.00 | 308.27 | 58 | 0x4 | 1.6021 | +0.001 | 0.208 | 1/6 |
| q74timedb | o128l74 | 12 | 1013.384 | 60.66 | 1.729 | 1005.00 | 308.09 | 58 | 0x4 | 1.6049 | +0.618 | 0.189 | 6/6 |
| q74timedb | o128n74 | 12 | 1014.802 | 60.75 | 1.482 | 1005.00 | 308.22 | 58 | 0x4 | 1.6013 | +0.760 | 0.202 | 6/6 |
| q74timed | mctrl50 | 12 | 1008.787 | 60.39 | 0.345 | 986.25 | 308.51 | 58 | 0x4 | 1.6180 | +0.000 | 0.000 | 0/6 |
| q74timed | m64a | 12 | 1009.693 | 60.44 | 1.347 | 990.00 | 308.35 | 58 | 0x4 | 1.6135 | +0.079 | 0.111 | 4/6 |
| q74timed | p56main | 12 | 1008.740 | 60.39 | 1.076 | 1008.75 | 308.17 | 58 | 0x4 | 1.6153 | -0.002 | 0.095 | 4/6 |
| q74timed | p73c | 12 | 1011.197 | 60.53 | 1.280 | 1005.00 | 308.39 | 58 | 0x4 | 1.6125 | +0.245 | 0.096 | 5/6 |
| q74timed | p73a | 12 | 1012.242 | 60.60 | 1.410 | 1005.00 | 308.44 | 58 | 0x4 | 1.6130 | +0.174 | 0.135 | 4/6 |
| q74timed | p73d | 12 | 1012.062 | 60.58 | 1.133 | 1005.00 | 308.13 | 58 | 0x4 | 1.6128 | +0.222 | 0.081 | 5/6 |
| q74timed | p73h | 12 | 1011.476 | 60.55 | 1.636 | 993.75 | 308.42 | 58 | 0x4 | 1.6026 | +0.258 | 0.055 | 6/6 |
| q74timed | m70a | 12 | 1009.888 | 60.45 | 0.866 | 986.25 | 308.38 | 58 | 0x4 | 1.6142 | +0.133 | 0.079 | 4/6 |
| q74timed | o74ah | 12 | 1002.425 | 60.01 | 0.671 | 997.50 | 308.26 | 58 | 0x4 | 1.6055 | -0.715 | 0.082 | 0/6 |
| q74timed | o74hh | 12 | 1003.256 | 60.06 | 1.340 | 990.00 | 308.25 | 58 | 0x4 | 1.6046 | -0.608 | 0.130 | 0/6 |
| q74timed | o74lh | 12 | 1008.609 | 60.38 | 0.362 | 1005.00 | 308.25 | 58 | 0x4 | 1.6023 | +0.019 | 0.067 | 3/6 |

The same timings compared with the earlier return worker.

| Test | Worker | Reference | Change % | SE | Wins |
|---|---|---|---:|---:|---:|
| q74timedb | p56128a | m128a64 | +0.349 | 0.092 | 6/6 |
| q74timedb | p128c73 | m128a64 | +0.199 | 0.152 | 4/6 |
| q74timedb | p128a73 | m128a64 | +0.112 | 0.140 | 4/6 |
| q74timedb | p128d73 | m128a64 | +0.127 | 0.109 | 5/6 |
| q74timedb | p128h73 | m128a64 | +0.301 | 0.140 | 4/6 |
| q74timedb | m128a70 | m128a64 | +0.130 | 0.094 | 5/6 |
| q74timedb | o128a74 | m128a64 | -0.214 | 0.102 | 1/6 |
| q74timedb | o128h74 | m128a64 | -0.334 | 0.078 | 0/6 |
| q74timedb | o128l74 | m128a64 | +0.281 | 0.147 | 5/6 |
| q74timedb | o128n74 | m128a64 | +0.422 | 0.109 | 6/6 |
| q74timed | p56main | m64a | -0.080 | 0.143 | 3/6 |
| q74timed | p73c | m64a | +0.166 | 0.135 | 4/6 |
| q74timed | p73a | m64a | +0.095 | 0.171 | 4/6 |
| q74timed | p73d | m64a | +0.144 | 0.175 | 4/6 |
| q74timed | p73h | m64a | +0.180 | 0.137 | 5/6 |
| q74timed | m70a | m64a | +0.054 | 0.078 | 4/6 |
| q74timed | o74ah | m64a | -0.793 | 0.124 | 0/6 |
| q74timed | o74hh | m64a | -0.686 | 0.156 | 0/6 |
| q74timed | o74lh | m64a | -0.060 | 0.090 | 2/6 |

The same series comparing each change with its direct predecessor or the
revised middle pair.

| Worker | Reference | Change % | SE | Wins |
|---|---|---:|---:|---:|
| p128h73 | m128a70 | +0.171 | 0.068 | 5/6 |
| o128n74 | m128a70 | +0.292 | 0.059 | 6/6 |
| p73h | m70a | +0.126 | 0.121 | 5/6 |
| o74lh | m70a | -0.114 | 0.040 | 0/6 |
| p128c73 | p56128a | -0.150 | 0.148 | 3/6 |
| p128a73 | p56128a | -0.236 | 0.142 | 2/6 |
| p128d73 | p56128a | -0.221 | 0.092 | 2/6 |
| p128h73 | p56128a | -0.048 | 0.105 | 3/6 |
| p73c | p56main | +0.247 | 0.147 | 5/6 |
| p73a | p56main | +0.176 | 0.168 | 4/6 |
| p73d | p56main | +0.224 | 0.087 | 5/6 |
| p73h | p56main | +0.261 | 0.146 | 5/6 |
| o128a74 | p128h73 | -0.513 | 0.070 | 0/6 |
| o128h74 | p128h73 | -0.633 | 0.087 | 0/6 |
| o128l74 | p128h73 | -0.020 | 0.050 | 2/6 |
| o128n74 | p128h73 | +0.121 | 0.065 | 5/6 |
| o74ah | p73h | -0.971 | 0.111 | 0/6 |
| o74hh | p73h | -0.864 | 0.180 | 0/6 |
| o74lh | p73h | -0.239 | 0.118 | 1/6 |

Keep h as the reference if testing a projected pair again. Here p128h73
and p73h gained 0.637% and 0.258% against their respective independent
controls. Compared with the new middle pair, h gained 0.171%, SE 0.068 on
CUDA 12.8.93, and 0.126%, SE 0.121 on CUDA 13.4.92. The high-clock result
on SXM was also close, with both below the independent control. This is a
small enough difference to defer a change to the worker's layout. The
improvement over the previous projected worker on SXM is substantial but
did not transfer to the lower clock with CUDA 12.8.93.

# Two cooperative pairs per grid

## Plan before changes, 2026-12-19 UTC

The tests in [embeddingrelease.md](embeddingrelease.md) first improved the
opening pair by up to 0.46%, SE 0.30 in direct launches. The much larger
difference on graph timings came with a slow control. The worker already
excludes the cooperative first product from its graph. Separately,
[projectionrelease.md](projectionrelease.md) found h ahead of the
independent products by 1.04% to 1.43%. Compare two independent pairs in
the same worker against the earlier projected version. Target 0.2 to 0.4%
on the worker from changing just the first pair.

Place the small embedding rings and the side embedding region after row
tile 544 in activation buffer 1. The first hidden product uses row tiles 0
through 533 of the same allocation. Put the counters at its far end. The
second product can then write the full logical output to buffer 0. Nothing
from the first two layers persists past the join other than the second
product. Use the existing projected pair for the final layers, reusing
buffer 1 and writing the existing partial array. This does not require a
third full-size activation buffer. The prefix needs a short side pass
across 36 rather than 160 row tiles. Keep the two 192-row activation tiles
of each input band adjacent. Retain the current fallbacks for smaller
requests, ensure weight readiness before starting layer 2, and use direct
execution for the opening two layers. Compare the output streams and test
both types of launch before measuring changes.

## Code and host verification

Use h from [the final pair](projectionworker.md) and four variations of
the first pair from [the opening timing tests](embeddingrelease.md).
Letters a and h keep two full slots for a fast reader, l and n use 20
rolling columns. Letters a and l signal from each warpgroup, h and n once
per block. The independent graph comparisons on both boards gave a false
advantage for the opening pair. Use the existing split between the opening
direct launch and the remaining graph in the complete workers. All four
sources share the same tpow_solver.cu and projected_pair.cuh. The
following SHA-256 values also cover the distinct opening headers and the
12.8.93 builds.

```
8dfa1be3475b5c8100bc836533d6548eed4e3e9dac7e6eef671d2d370fbd6be5  o74ah/tpow_solver.cu
97507a4705fe95d3b67d4d2b9edcfea25d5fa8fe0a13fba22df53db81388fb45  o74ah/opening_pair.cuh
c7d5df0b1cac0f873bf413a6af1edebad6832c0fc73f0bc157946605b4272dce  o74hh/opening_pair.cuh
1ab781ff6200f330bf21a2bab5f4723a4544f2af67f6d4246167092669fc329a  o74lh/opening_pair.cuh
524531ae8ec1631fccdf56d7e53e34eba7f5c0d8720f1946e6725c80895fbcca  o74nh/opening_pair.cuh
cc9304621679dd681f0d96937f132b8ce4be1de9de3a508dbd6e9599056e1332  o128a74
e1b9372bf5c588cc6a86661b5881811de995ff1de9c2a2b060209a8ad9673547  o128h74
0923c9f7cea877db0263f65ea19f71ba5a8b45e4a0e6c8629e15174e688a7081  o128l74
f85b6b8a5aacbc0255fefadb5b10843c4263f0a469819c84584580b520d1f1aa  o128n74
```

As in [the final pair build](projectionworker.md), compile with CUDA
13.4.92, sm_90a and the same include paths. Compile the two direct
variants o74hhx and o74lhx with -DTPOW_GRID_GRAPHS=0. Other commands
follow.

```
export TPOW_BUILD_SANDBOX=auto
for l in a h l n; do
    f="$tmp/work134/o74${l}h"
    tools/build-solver.sh "$f" sm_90a "$tmp/bin134/o128${l}74"
    tools/run-host-test.sh "$f" tests/vectors/tpow-v1.json 2
done
cd "$tmp/work134"
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" pos74.cpp -o pos74 && ./pos74
```

All four host tests passed. The position checker now also enforces a
534-tile-row bound for the intermediate storage and 52 rows at the scratch
offset of 544. It checked the full 1056 rows of the second output over 140
combinations of placement and variant, 4730880 tiles, 75694080 transfers
and 47040000 peer checks. No cycles in that test.

After comparing encoded GPU instructions with cuobjdump as before, 45 of
46 kernels were identical within each compiler group. The changed one was
opening::co_pair. It has 52 static IGMMA, eleven WARPGROUP.DEPBAR and five
REDG instructions. No C751 warnings or suspect uniform-register overlap in
the twelve polling loops. CUDA 12.8.93 uses 162 registers except l at 168,
with no stack or local memory. CUDA 13.4.92 uses 162 except n at 168.
Exclude o74nh, which has an eight-byte frame and four bytes of loads and
stores from spills.

## NVL checks

Same 310 W H100 NVL, driver 595.112.07 and host as
[projectionworker.md](projectionworker.md). That note includes the joint
checks and timings against fdb2f20 and ready43. The seven workers here
passed the 512 conformance checks, 53 full streams including the long
replay and 192 independent samples. Both direct versions below produced
1216542 matching bytes and zero memcheck errors.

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
for f in ['o74hhx','o74lhx']:
 print('start',f,flush=True)
 a=subprocess.run(['/workspace/bin/'+f],input=Path("request").read_bytes(),stdout=subprocess.PIPE,timeout=33)
 print(f,a.returncode,len(a.stdout),flush=True)
 assert a.returncode==0 and a.stdout==Path("control").read_bytes()
PY
timeout -k2 81 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --target-processes all --error-exitcode 55 python3 -u call.py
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
for k in h a l n;do
    out="/tmp/tpow-jobs/q74cert$k/local-gpu"
    ./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/o128${k}74 --out-dir "$out" --note 'Use two pairs of hidden products on the full grid'
done
```

| Worker | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Init s |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| o128a74 | 1115.193 | 66.76 | 1.522 | 1483.75 | 197.81 | 46 | 0x4 | 1.4113 | 0.470 |
| o128h74 | 1114.826 | 66.74 | 0.656 | 1473.75 | 196.81 | 46 | 0x4 | 1.3782 | 0.468 |
| o128l74 | 1115.207 | 66.76 | 0.132 | 1441.25 | 192.70 | 45 | 0x4 | 1.3793 | 0.449 |
| o128n74 | 1120.856 | 67.10 | 0.591 | 1481.25 | 196.02 | 45 | 0x4 | 1.4073 | 0.451 |

## Verdict

The shared worker tables and exact commands are in
[projectionworker.md](projectionworker.md). With CUDA 12.8.93, o128n74
gained 0.760%, SE 0.202 over ready43. This was the largest paired gain,
although the medians alone favor the older p56128a. Against the immediate
predecessor p128h73, n gained 0.121%, SE 0.065. The result on 13.4.92 for
n is unavailable due to register spills. Letter l lost 0.020% against that
predecessor and 0.239% against p73h on the other compiler. The larger
buffers lost on every pair on both compilers. Do not retain the opening
changes on this evidence. In particular the 0.760% measurement includes
the effect of the projected pair, and cannot be attributed entirely to the
opening.

# Preparing the short opening for a complete solver

## Prediction before cleanup, 2026-12-19 UTC

The [short opening](shortworker.md) beat ready43 in all six pairs on a
stock board with both compilers. It also gained 0.434% with standard error
0.054 against the earlier complete version with the same projection. Keep
those exact operations and timing dependencies while removing code that is
never selected in the opening, including diagnostic miss injection, unused
projection code and the now-absent separate prefill. The objective here is
to keep the gain and simplify the implementation. A change of more than
about 0.2 percent from the measured build or any change to the critical
instruction streams needs another look. Use the same opening with the
chosen [final pair](pairedworker.md) when its measurements are available.
Keep the existing partial-grid path and all existing fallback checks.
Recheck the generated code, complete outputs, CPU reference samples,
sandboxed build and the full local profile after selection.

## Opening cleanup

Combined the two embedding loops into a single template. Removed unused
head and one-column paths, the obsolete side prefill kernel, artificially
forced misses and unused final-pair arguments. Selected the same rolling
storage and serpentine traversal directly, then checked them against the
exact header from t97i. An out-of-tree host comparison checked every one
of the 35 layouts, every step and operand panel in the large launch, the
end paths and the two independent sets with all possible retry lengths.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check101.cpp -o check101
./check101
```

All comparisons passed for 967,680 plan positions, 3,100,672 tiles and
15,482,880 stages. This check compares only the coordinate and release
logic. Generated instructions and device behavior are checked separately
below.

## Generated instructions

```
TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/x101i" tests/vectors/tpow-v1.json 2
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/x101i" sm_90a "$tmp/bin134/x128i101"
```

The two known answers matched. Used CUDA 12.8.93 above and CUDA 13.4.92
for x101i using the same options as t97i. No spills or C751 warnings.
Compared every kernel with the respective CUDA build of t97i. Of 49
kernels, one was removed and 44 retained their instruction sequences.
Three co_end specializations differed only in the argument offset for
layout, from 0x240 to 0x230 after removing two unused pointers. In co_side
eight positions changed, due to a swap of registers 8 and 9 and two
reordered pairs of integer instructions. Both compilers made the same
changes and retained the entire co_pair, feed_first and again16 sequences.
In CUDA 13.4.92 co_pair still uses 162 registers, in 12.8.93 it uses 168.
No local loads or stores in these four opening kernels and no polling
conflicts flagged by the instruction check. Full trials are still
required.

Made the same change to the s and p versions of the [two short
grids](pairedworker.md). With CUDA 13.4.92, both x101s and x101p retained
46 of 51 kernels exactly, removed the unused one and showed the same four
instruction changes as x101i. Both used 162 registers for co_pair without
spills or C751 warnings. All instructions in the final pair were
unaffected. The sandboxed host test passed both units in each case.

```
for l in s p; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/x101$l" tests/vectors/tpow-v1.json 2
done
```

## Staged worker

Selected x101s as a control for the column-return experiments. The parent
v100s had the largest mean gain at both request lengths in the comparisons
with CUDA 13.4.92, but the full-length comparison could not distinguish it
from t97i. Kept the latter as an extra control. Checked the source against
the local development copies and removed the unused middle-pair header.
The staged translation unit and two new headers have these SHA-256 values.

```
8cf73e2a67c721fd226e1b9009632cbd9a800c9c81c2b125a96bba998a0e3f10  tpow_solver.cu
23e4e5e0f3d371f578900c3c8511d2c2b147a6adf4eaacfa616b79796048f00c  projected_pair.cuh
c64705626ec5cc027de14e4f588b688b0d4bfc9a0481a4c71c7957db5dee2e78  opening_pair.cuh

git diff --check
python3 tools/check-repo.py
export TPOW_BUILD_SANDBOX=auto
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 2
tools/build-solver.sh solvers/h100-nvl sm_90a build/release101-sm90a
sha256sum build/release101-sm90a
```

All passed using CUDA 12.8.93, including bubblewrap and seccomp. The
executable r101stage has SHA-256
`555eaad052c3e8fb44edf148c1f07aa185c783065a65548b8094eb9c3c477728`. The
two host digests matched. Existing unused-variable and unused-function
warnings remain. No C751 warnings or spills. Compared with v128s100 it
retained 46 instruction sequences, removed an unused function and showed
the same four expected differences as the 13.4.92 binary. The numerical
and ordinary local profile checks below use this exact build.

## Full-worker control

Stock NVIDIA H100 NVL at the default 310 W, driver 595.112.13, EPYC 9654
96-Core Emb Processor, 2026-12-19 UTC. All results here and in the
associated comparison of [column return](columnworker.md) are local
development checks. An initial launch of the control script overlapped a
file transfer and could not open the script. Installed the verified files
and ran the untouched fdb2f20 executable with CUDA 13.4.92 before
evaluating the new source on this device. It passed the known-answer
check. Two full-length calls gave a median 995.066 TOPS, 59.57% of nominal
peak, spread 0.057%, median 990 MHz and 308.41 W, maximum 45 °C, mask 0x4
and 0.0099 CPU cores maximum.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig`

## Local host and ranked commands

```
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
./target/release/tpow-kat check tests/vectors/tpow-v1.json
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

All eight host answers and the Rust known answers passed. Both Yukon
commands stopped at the missing nvidia-smi on the build host and exited 1.
The second completed the sandboxed build. Its 8,987,808-byte binary
differed from r101stage only at the 20 bytes of the GNU build ID and the
10 bytes identifying the temporary main.o directory. The GPU checks used
the actual H100 NVL below with the standard local profile. No benchmark
setting was changed.

## Comparing complete returns

```
REPLAY=1 timeout -k3 333 python3 -u /workspace/scope/bounds35.py ready43 v100s x101i x101s x101p r101stage c102n c102g c102w c128g102 c102x c102z
RAYON_NUM_THREADS=5 ./ref35 <q102bounds.samples | tee q102bounds.rust
```

All 12 workers matched over 53 cases, 7,939,172 units each, 47 seeds, with
nine intervals reaching the maximum. All 192 distinct Rust comparisons
matched over 31 seeds. The table shows one historical 4,194,304-unit
request per worker for correctness, without telemetry or spread. x101i
uses the longer projection. x101s and p are the cleaned versions of v100s
and p. The c variants are the [column-return comparison](columnworker.md),
with forced misses on x and z.

| Worker | TOPS | Peak % | CPU |
|---|---:|---:|---:|
| ready43 | 996.855 | 59.67 | 0.0099 |
| v100s | 1021.654 | 61.16 | 0.0113 |
| x101i | 1016.264 | 60.84 | 0.0101 |
| x101s | 1018.075 | 60.94 | 0.0112 |
| x101p | 1017.630 | 60.92 | 0.0112 |
| r101stage | 1018.161 | 60.95 | 0.0112 |
| c102n | 1019.712 | 61.04 | 0.0101 |
| c102g | 1019.061 | 61.00 | 0.0090 |
| c102w | 1018.514 | 60.97 | 0.0090 |
| c128g102 | 1016.519 | 60.85 | 0.0090 |
| c102x | 958.538 | 57.38 | 0.0085 |
| c102z | 943.370 | 56.47 | 0.0073 |

## Local GPU profile

The staged worker was built with CUDA 12.8.93, pinned CUTLASS and the
repository sandbox. The rental container uses the unsandboxed local mode
for the standard local-gpu profile. No CLI overrides. Each worker used one
warm-up and three measured calls of 262,144 units each. Checked all eight
run reports and score files, including all executable hashes against the
files on the build host, each set of four fresh inputs, CPU usage and the
full 512 conformance checks plus 1,032 audits. All passed. Test suffixes
r, i, s, p, n, g, w and y refer to r101stage, x101i, x101s, x101p, c102n,
c102g, c102w and c128g102. Only r and y used 12.8.93. All others used
13.4.92. The table gives measured telemetry. Including the warm-up, no
worker used more than 0.0391 CPU cores on a trial. Initialization on
r101stage took between 0.476 and 0.584 seconds.

```
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
sha256sum --quiet -c work102.sha256
echo "555eaad052c3e8fb44edf148c1f07aa185c783065a65548b8094eb9c3c477728  r101stage" | sha256sum -c -
date -u
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/r101stage --out-dir "$out" --note 'Check paired grids and reader recovery'
```

| Test | TOPS | Peak % | Spread % | MHz | W | Max °C | Max cores | Audits | Mask |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| q102certr | 1103.786 | 66.08 | 1.269 | 1491.25 | 195.44 | 50.0 | 0.0000 | 1032 | 0x4 |
| q102certi | 1106.947 | 66.26 | 0.055 | 1512.50 | 193.54 | 49.0 | 0.0196 | 1032 | 0x4 |
| q102certs | 1106.645 | 66.25 | 0.944 | 1468.75 | 197.47 | 47.0 | 0.0195 | 1032 | 0x4 |
| q102certp | 1110.866 | 66.50 | 0.127 | 1492.50 | 190.74 | 46.0 | 0.0196 | 1032 | 0x4 |
| q102certn | 1107.295 | 66.29 | 0.294 | 1490.00 | 191.94 | 46.0 | 0.0196 | 1032 | 0x4 |
| q102certg | 1109.074 | 66.39 | 0.174 | 1503.75 | 196.35 | 45.0 | 0.0391 | 1032 | 0x4 |
| q102certw | 1106.584 | 66.24 | 0.582 | 1477.50 | 195.71 | 45.0 | 0.0195 | 1032 | 0x4 |
| q102certy | 1111.901 | 66.56 | 0.578 | 1477.50 | 193.27 | 45.0 | 0.0196 | 1032 | 0x4 |

## Matched timings

Compare all outputs on the same fresh seed and offset for each pass. Use
the same order within a pair, reversed for the second member. Average the
gains of paired sums and give the standard error in percentage points. The
clock and power fields are medians, temperature is the maximum and the
nominal dense peak is 1,670.5 TOPS.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py ready43 v100s x101i x101s r101stage c102n c102g c102w c128g102
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q102time | ready43 | 12 | 1005.394 | 60.19 | 0.974 | 986.25 | 308.75 | 57 | 0x4 | 0.0138 | +0.000 | 0.000 | 0/6 |
| q102time | v100s | 12 | 1019.783 | 61.05 | 1.651 | 1023.75 | 308.54 | 58 | 0x4 | 0.0140 | +1.378 | 0.208 | 6/6 |
| q102time | x101i | 12 | 1018.991 | 61.00 | 1.002 | 1020.00 | 308.50 | 57 | 0x4 | 0.0140 | +1.292 | 0.171 | 6/6 |
| q102time | x101s | 12 | 1021.654 | 61.16 | 1.325 | 1031.25 | 308.55 | 57 | 0x4 | 0.0140 | +1.596 | 0.070 | 6/6 |
| q102time | r101stage | 12 | 1021.831 | 61.17 | 1.472 | 1020.00 | 308.63 | 57 | 0x4 | 0.0139 | +1.483 | 0.144 | 6/6 |
| q102time | c102n | 12 | 1020.471 | 61.09 | 1.661 | 1035.00 | 308.24 | 57 | 0x4 | 0.0141 | +1.572 | 0.130 | 6/6 |
| q102time | c102g | 12 | 1022.933 | 61.24 | 1.040 | 1027.50 | 308.48 | 57 | 0x4 | 0.0188 | +1.722 | 0.073 | 6/6 |
| q102time | c102w | 12 | 1024.798 | 61.35 | 1.886 | 1035.00 | 308.51 | 57 | 0x4 | 0.0141 | +1.809 | 0.107 | 6/6 |
| q102time | c128g102 | 12 | 1021.171 | 61.13 | 1.500 | 1020.00 | 308.71 | 58 | 0x4 | 0.0140 | +1.568 | 0.073 | 6/6 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q102time | x101s | v100s | +0.216 | 0.145 | 5/6 | -0.184 | +0.859 |
| q102time | r101stage | x101s | -0.111 | 0.095 | 2/6 | -0.353 | +0.196 |
| q102time | c102n | x101i | +0.278 | 0.182 | 4/6 | -0.282 | +0.928 |
| q102time | c102g | x101s | +0.124 | 0.100 | 4/6 | -0.193 | +0.411 |
| q102time | c102w | x101s | +0.211 | 0.134 | 5/6 | -0.423 | +0.447 |
| q102time | c102w | c102g | +0.086 | 0.139 | 5/6 | -0.525 | +0.409 |
| q102time | c102g | c128g102 | +0.152 | 0.092 | 5/6 | -0.088 | +0.562 |
| q102time | c128g102 | r101stage | +0.085 | 0.169 | 4/6 | -0.588 | +0.598 |
| q102time | x101s | x101i | +0.301 | 0.131 | 4/6 | -0.035 | +0.688 |

Rechecking x101s against the uncleaned v100s gave a mean +0.216%, SE
0.145. The six gains were −0.184, +0.859, +0.124, +0.039, +0.129 and
+0.329%, median +0.126%. The change is concentrated in one pair. This fits
the instruction comparison and does not provide evidence of an independent
gain from cleanup. x101s beat ready43 in every pair with an average of
+1.596% and a minimum of +1.279%. The 12.8.93 build of the same source
gained 1.483%.

## Decision

On 4,194,304-unit calls the CUDA 13.4.92 builds x101s and
c102g beat the CUDA 12.8.93 build ready43 in all five pairs.
This comparison includes both code and compiler effects. The former gained 1.890% with standard
error 0.092 percentage points. The latter gained 1.949% with SE
0.057. The direct difference for adding the column decisions
was +0.059% with SE 0.064, winning three of five. We have no
clear full-length advantage for the extra credits. Keep x101s.
The direct comparison between complete workers matters more
here than the isolated improvement in the last two products.

See the [longer comparison](columnworker.md) for all measurements.
The [opening variant](openingcolumns.md) likewise failed to give
a significant gain. The [entry](pairedentry.md) uses the source
from the staged build above, including the opening and projection
updates, without per-column credits.

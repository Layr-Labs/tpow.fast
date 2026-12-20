# Worker with both short grids

## Prediction before changes, 2026-12-19 UTC

The first screen of the [four-block projection](fourprojection.md) put
fh98a and p about 0.4% ahead of the previous projected pair in isolation,
using 248 main steps and two short runs in a separate stream. Test them
with the i version of the [five-step opening](shortworker.md). Their work
distribution and additional launch could help by about 0.2% on a complete
worker if the time saving carries over. Include the same 248-step
arrangement with only paired activation transfers as an extra control.
Compare on the CUDA version used on the ranked device and verify that the
compiler does not change the first two layers. Maintain the same
end-of-run projection checks, launch fallback, occupancy requirements, use
of all input positions and partial-grid behavior. Recheck the forced
late-reader recovery on both ends.

## Schedule checks

The retained t97i opening gained 0.434% versus the preceding opening in a
complete worker. For the new last pair use v100a for fh98a, v100p for
fh98p and v100s for the width-two sc95a. In v100z exercise the same forced
opening as t97z and force a projection miss at visit 137 on block 13 in a.
Compare the projected schedule headers with the original independently
checked three versions across all 35 layouts.

```
for l in a p s z; do
    g++ -std=c++17 -Wall -Wextra -O3 -I "$src" check100$l.cpp -o check100$l && ./check100$l
done
```

All four passed with 1145760 positions, 6666240 stages and 486096 retry
tiles each. The two shorter launches cover rows 287 to 317 and the
projection suffix replay ends below row 287.

The longer [repeat](fourprojection.md) put sc95a in front on this device.
The other short variants lost their initial advantage. The speed decision
should therefore use the gains against t97i, with particular attention to
s and its sample uncertainty. Include the same three builds with CUDA
12.8.93. If any gain is promising, check it on full-length requests. Also
repeat t97i versus ready43 at the full size. The wider spread in the first
matched pair on the [last board](shortworker.md) makes that an important
control.

```
for l in a p s z; do
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$tmp/work134/v100$l" tests/vectors/tpow-v1.json 2
done
for l in s a p; do
    TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$tmp/work134/v100$l" sm_90a "$tmp/bin134/v128${l}100"
done
```

All four host checks passed with the two expected digests. CUDA 13.4.92,
using the same build command as t97i, gave 154 registers in each of the
two new kernels on all four versions, no spills or C751 warnings. Compared
the instruction sequences against the corresponding t97i or t97z
reference. Of the 49 kernels, only projected::together, finish,
clear_suffix and extra changed. The new kernels are short_run for each
layer. The five large kernels that changed or were added showed no local
memory loads or stores and no suspect polling conflicts.

CUDA 12.8.93 also retained 45 of 49 instruction streams in each case with
changes restricted to those same four and the two additions. Again the
short kernels used 154 registers and the five larger bodies audited in
each variant passed the same checks.

## Development control

On 2026-12-19 UTC a second stock NVIDIA H100 NVL at the default 310 W,
driver 595.112.07, EPYC 9374F 32-Core. The untouched fdb2f20 control with
CUDA 13.4.92 passed its known-answer check. Over two 4,194,304-unit calls
its median was 974.535 TOPS, 58.34% of nominal peak, spread 0.319%, 975
MHz, 308.21 W, maximum 47 °C, mask 0x4 and 0.0086 CPU cores maximum. All
these comparisons are for development.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 80 python3 -u /workspace/mirror.py orig`

## Comparing complete returns

```
REPLAY=1 timeout -k3 299 python3 -u /workspace/scope/bounds35.py ready43 t128i97 v128a100 v128p100 v128s100 t97i v100a v100p v100s v100z
RAYON_NUM_THREADS=5 ./ref35 <q100bounds.samples | tee q100bounds.rust
```

All ten workers passed the initial known answer checks and returned the
same complete digest streams across all 53 calls, 7,939,172 units per
worker, 47 seeds, with nine calls reaching the domain limit. The separate
Rust reference agreed on 192 distinct units over 31 seeds. The table shows
one historical 4,194,304-unit replay per worker. No spread or GPU
telemetry measured on this check. The diagnostic v100z forces retries on
all three sets of independent readers and is excluded from paired timing.

| Worker | TOPS | Peak % | CPU |
|---|---:|---:|---:|
| ready43 | 977.245 | 58.50 | 0.0086 |
| t128i97 | 990.499 | 59.29 | 0.0098 |
| v128a100 | 988.099 | 59.15 | 0.0098 |
| v128p100 | 989.683 | 59.24 | 0.0076 |
| v128s100 | 993.247 | 59.46 | 0.0077 |
| t97i | 990.359 | 59.29 | 0.0087 |
| v100a | 989.858 | 59.26 | 0.0109 |
| v100p | 983.939 | 58.90 | 0.0109 |
| v100s | 983.884 | 58.90 | 0.0109 |
| v100z | 829.909 | 49.68 | 0.0092 |

## Local GPU profile

Unmodified local-gpu checks without overrides, using a distinct output
directory for each binary. The remote container used unsandboxed local
mode. Verified executable hashes after transfer. Test suffixes a, b, p, q,
s and t denote v100a, v128a100, v100p, v128p100, v100s and v128s100. Each
passed all 512 public conformance checks and 1,032 CPU audits. Compare on
longer runs below because of the change in temperature between these short
checks.

```
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
sha256sum --quiet -c work100.sha256
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/$name --out-dir "$out" --note 'Check short grids in opening and projection'
```

| Test | TOPS | Peak % | Spread % | MHz | W | Max °C | Max cores | Audits | Mask |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|
| q100certa | 1082.273 | 64.79 | 1.176 | 1452.50 | 210.21 | 69.0 | 0.0190 | 1032 | 0x4 |
| q100certb | 1080.842 | 64.70 | 0.145 | 1456.25 | 204.03 | 67.0 | 0.0191 | 1032 | 0x4 |
| q100certp | 1087.945 | 65.13 | 0.618 | 1463.75 | 206.75 | 65.0 | 0.0386 | 1032 | 0x4 |
| q100certq | 1089.168 | 65.20 | 0.578 | 1465.00 | 201.85 | 63.0 | 0.0193 | 1032 | 0x4 |
| q100certs | 1088.858 | 65.18 | 0.697 | 1482.50 | 203.88 | 62.0 | 0.0193 | 1032 | 0x4 |
| q100certt | 1099.386 | 65.81 | 2.001 | 1486.25 | 206.53 | 61.0 | 0.0195 | 1032 | 0x4 |

## Paired timing

Use the [same procedure](shortworker.md). Reverse the order of each pass
on the next pass. Check all outputs per seed and average the percentage
gains for the ratios of the paired sums. SE in percentage points.

```
REPS=6 UNITS=1013760 WARM=0 GATE=78 timeout -k2 402 python3 -u /workspace/mirror.py ready43 t128i97 v128a100 v128p100 v128s100 t97i v100a v100p v100s
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q100time | ready43 | 12 | 960.622 | 57.51 | 4.784 | 960.00 | 308.15 | 72 | 0x4 | 0.0138 | +0.000 | 0.000 | 0/6 |
| q100time | t128i97 | 12 | 975.811 | 58.41 | 4.948 | 1005.00 | 308.07 | 73 | 0x4 | 0.0134 | +1.385 | 0.082 | 6/6 |
| q100time | v128a100 | 12 | 976.538 | 58.46 | 4.298 | 993.75 | 307.93 | 73 | 0x4 | 0.0136 | +1.648 | 0.066 | 6/6 |
| q100time | v128p100 | 12 | 971.410 | 58.15 | 3.698 | 990.00 | 308.07 | 73 | 0x4 | 0.0177 | +0.874 | 0.179 | 6/6 |
| q100time | v128s100 | 12 | 974.563 | 58.34 | 4.141 | 990.00 | 308.07 | 72 | 0x4 | 0.0136 | +1.326 | 0.106 | 6/6 |
| q100time | t97i | 12 | 976.710 | 58.47 | 3.855 | 1005.00 | 307.82 | 73 | 0x4 | 0.0134 | +1.466 | 0.132 | 6/6 |
| q100time | v100a | 12 | 977.188 | 58.50 | 3.568 | 1005.00 | 308.09 | 73 | 0x4 | 0.0137 | +1.622 | 0.080 | 6/6 |
| q100time | v100p | 12 | 979.522 | 58.64 | 4.504 | 1005.00 | 307.99 | 72 | 0x4 | 0.0138 | +1.653 | 0.149 | 6/6 |
| q100time | v100s | 12 | 978.572 | 58.58 | 3.178 | 1020.00 | 307.96 | 73 | 0x4 | 0.0180 | +1.721 | 0.091 | 6/6 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q100time | v128a100 | t128i97 | +0.259 | 0.096 | 5/6 | -0.036 | +0.642 |
| q100time | v128p100 | t128i97 | -0.504 | 0.202 | 1/6 | -1.076 | +0.223 |
| q100time | v128s100 | t128i97 | -0.058 | 0.127 | 2/6 | -0.299 | +0.526 |
| q100time | v100a | t97i | +0.155 | 0.077 | 5/6 | -0.139 | +0.365 |
| q100time | v100p | t97i | +0.186 | 0.182 | 5/6 | -0.686 | +0.474 |
| q100time | v100s | t97i | +0.252 | 0.087 | 5/6 | -0.011 | +0.580 |
| q100time | v100a | v128a100 | -0.025 | 0.055 | 3/6 | -0.192 | +0.174 |
| q100time | v100p | v128p100 | +0.774 | 0.157 | 6/6 | +0.342 | +1.343 |
| q100time | v100s | v128s100 | +0.390 | 0.100 | 6/6 | +0.193 | +0.706 |
| q100time | t97i | t128i97 | +0.080 | 0.158 | 3/6 | -0.445 | +0.521 |

Both compilers improved on the baseline with the 256-step opening at the
front. Under CUDA 13.4.92, shortening the projected grid brought 0.155 to
0.252% more versus t97i. The 12.8.93 build of p went in the opposite
direction and the 12.8.93 build of s had no clear advantage over the
longer grid. The a variant gave a smaller but more consistent improvement
across compilers. Check the two fastest 13.4.92 workers (s and p by paired
gain) against t97i and ready43 on complete 4,194,304-unit calls.

## Full-length requests

Compare the four binaries on the same input in each pass. Every pass uses
a fresh seed and offset. All complete outputs matched again across eight
passes.

```
REPS=4 UNITS=4194304 WARM=0 GATE=78 timeout -k2 418 python3 -u /workspace/mirror.py ready43 t97i v100s v100p
```

| Test | Worker | Trials | TOPS | Peak % | Spread % | MHz | W | Max C | Mask | Max cores | Change % | SE | Wins |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|
| q100long | ready43 | 8 | 982.698 | 58.83 | 2.223 | 975.00 | 308.42 | 69 | 0x4 | 0.0108 | +0.000 | 0.000 | 0/4 |
| q100long | t97i | 8 | 996.403 | 59.65 | 1.021 | 1020.00 | 308.31 | 68 | 0x4 | 0.0111 | +1.675 | 0.138 | 4/4 |
| q100long | v100s | 8 | 996.337 | 59.64 | 1.405 | 1020.00 | 308.27 | 68 | 0x4 | 0.0122 | +1.702 | 0.203 | 4/4 |
| q100long | v100p | 8 | 995.244 | 59.58 | 1.318 | 1012.50 | 308.32 | 68 | 0x4 | 0.0121 | +1.619 | 0.167 | 4/4 |

| Test | Worker | Reference | Change % | SE | Wins | Min % | Max % |
|---|---|---|---:|---:|---:|---:|---:|
| q100long | v100s | t97i | +0.026 | 0.093 | 3/4 | -0.250 | +0.141 |
| q100long | v100p | t97i | -0.055 | 0.067 | 1/4 | -0.163 | +0.123 |
| q100long | v100p | v100s | -0.081 | 0.119 | 1/4 | -0.294 | +0.228 |

## Decision

The strongest gain on paired ratios came from v100s, ahead of ready43 in
all four pairs by an average of 1.702%. The first two pairs reached 2.027%
on average. The mean over all four provides a more conservative
comparison. The shorter projection by itself is inconclusive, just 0.026%
over t97i with a standard error of 0.093 percentage points and nearly
identical unpaired medians. The shorter test favored s against t97i and p
did worse on the older compiler. Carry s forward as a control for the
[column return](columnslots.md) tests with the cleaned opening. Keep i as
a simpler alternative. No official result here.

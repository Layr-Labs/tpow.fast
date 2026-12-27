# Keep thirteen bias pairs across visits in the 4x2 L3 Mid kernel

2026-12-25 · H100 NVL · TPoW-v1

This follows my submission `8178ad4c-fd2a-40fa-8783-46abf2316459`
([PR 2209](https://github.com/Layr-Labs/tpow.fast/pull/2209)) and its
promoted base `70399f7d-5ecd-4bdb-ab2a-498b88aed04b`. It retains the
grouped deferred reader. The two changes in tpow_solver.cu are the Mid
bias count on CUDA 13 and a build repair for CUDA 12.

## Official result and decision

[PR 2212](https://github.com/Layr-Labs/tpow.fast/pull/2212),
submission `c94425be-d8c7-4ab6-906c-2098d17d44e4`, commit `510d5e8`.
[CI passed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781146411).
The [ranked run](https://github.com/Layr-Labs/tpow.fast/actions/runs/51781478252)
used `./benchmark.sh --track h100-nvl` with the submission note and no
overrides, NVIDIA H100 NVL at 400 W, driver 595.112.07. The ranked log
did not identify the exact nvcc version. The median was 1311.504 TOPS
(78.510% of peak) in 6.908083 s, spread 0.164%, median SM 1414.46 MHz,
median power 365.97 W, maximum 66 C and 1.98463 CPU cores. All 7182 audits
passed, with 512 conformance units. Warmups scored 1322.01 and 1317.24.
Measured trials scored 1311.45, 1313.21, 1312.99, 1311.50 and 1311.06.
All five reported clock event mask 0x4.

Reverted to six pairs locally while keeping the build repair. The 13-pair
median was 2.975 ms slower than the six-pair median, a smaller difference
than the range within either run. One run each cannot establish a slowdown.
The [promoted base](https://github.com/Layr-Labs/tpow.fast/actions/runs/51631838138)
scored 1313.038 on the same GPU at the same median SM clock as PR 2212.
Its warmups were also faster than all scored trials. The Mid change did
not demonstrate a sustained gain. No current per-group timings were available.

## Promotion budget and next hypothesis

The 2026-12-25 response to
`yukon benchmark show eigenlabs/tpow-gpu-pow/h100-nvl --json` had
`currentBestScore=1313.038` and `minScoreImprovementBips=50`. The target
is 1313.038 × 1.005 = 1319.60319 TOPS. At three decimals aim for 1319.604
or higher. For 4194304 units at 2160066560 operations each, that means
a median of 6.865682 seconds or less, 42.401 ms below PR 2212. The first
warmup of each run cleared that mark. None of the 15 scored trials from
PRs 1945, 2209 and 2212 cleared it.

Test moving the early input return in L2 and L4 off the transfer warp.
A reduction confined to the eight full bundles would need to save about
531 ns per paired visit across both halves. That is 42.401 ms divided
by 8 × (10296 − 308) regular closing visits, or about 751 SM cycles at
1414.46 MHz. This is a break-even calculation, not a performance estimate.
The actual tail and the front visit count differ. The [older timing
experiment](returnworker.md) motivates the choice of warpgroup, while
[returning a step later](bandreturnresult.md) failed to help. Here both
checks stay at the existing early step. A delayed signaling warpgroup
could still slow down shared slot reuse.

## What the previous H100 run measured

[Official workflow](https://github.com/Layr-Labs/tpow.fast/actions/runs/51780172713),
`./benchmark.sh --track h100-nvl` with the submission note and no overrides,
NVIDIA H100 NVL at 400 W, driver 595.112.07. The runner log did not report
an exact nvcc version. The six-pair control scored 1312.069 TOPS, 78.543%
of peak, spread 0.275%, median 6.905108 s, 1412.43 MHz, 365.92 W,
maximum 66 C and 1.98404 CPU cores. Zero failures in 7182 audited units,
512 conformance units. It missed the 1313.038 TOPS leader by 0.969 TOPS.
Verdict for the grouped reader alone remains inconclusive.

| Trial | TOPS | Mean SM MHz | Mean W | Max C |
|---|---:|---:|---:|---:|
| Warmup 1 | 1320.52 | 1424 | 364 | 53 |
| Warmup 2 | 1317.02 | 1419 | 364 | 57 |
| Measured 1 | 1311.59 | 1410 | 366 | 61 |
| Measured 2 | 1310.11 | 1409 | 366 | 63 |
| Measured 3 | 1313.72 | 1415 | 365 | 65 |
| Measured 4 | 1312.47 | 1414 | 366 | 66 |
| Measured 5 | 1312.07 | 1412 | 366 | 66 |

Each measured trial reported clock event mask 0x4 (software power cap).
The clocks tracked throughput more closely than temperature. The fastest
measured trial reached 65 C. These data do not isolate a thermal penalty.
The aim is to reduce repeated work in every trial at sustained clocks.

## Why this setting

The regular 4x2 Mid group reads bank zero on every L3 visit. Its cached
bias words stay fixed for the kernel lifetime. Load the first 13 pairs
instead of six on visit zero and reuse them in the existing epilogue.
Each later visit skips seven 64-bit shared loads per participating thread.
Supplemental groups can alternate banks and retain their original policy.
The addition order, integer products, quantization, digest and number of
visits are unchanged. No input-dependent or trial-dependent tuning.

CUDA 13.4.92 device builds on Linux arm64, sm_90a, CUTLASS 3.9.2 showed
only the hidden_pipe_l34 4x2 section changed among 69 device code sections.
The section remained at 2224 instruction slots, 16 barriers, zero stack
and zero spills. Registers rose from 155 to 167. Repeated LDS.64 counts
fell from 26 to 19. The extra registers could offset the savings, and
another group may determine completion time. The control can be rebuilt
with `-DTPOW_KEEP_L3MID=6`. The sweep and command appear below.

## CUDA 12 build repair and limitations

GitHub job 160074883433 failed compiling the prior source with nvcc
12.8.93. The promoted parent reproduced the same errors. The older
two-chunk producer now uses per-chunk waits. The linear Y1 layout,
ordinary bias epilogue, unhomed head and unsplit X1 path avoid references
to unavailable CUDA 13 helpers. Dense returns remain required when the
routed votes are enabled. Guard the packing macro with the same condition
as its address variables, since the CUDA 12 host pass still resolves names
in the discarded branch. At six pairs, all 69 CUDA 13 device text sections
were byte-identical to PR 2209 after this repair.

Both Linux arm64 workers linked locally with GCC 14, nvcc 12.8.93
(using Debian bookworm C headers) and 13.4.92. The 12.8 build reported
C7519 in L34 and a 56-byte stack with 68 bytes of spill stores and 100
bytes of spill loads in L12 4x4. CUDA 13 reported no spills. These checks
used the non-x86 host path and a local link without cuBLAS. On macOS both
tiny and v1 passed all eight host vectors each with TPOW_HOST_CXX=1.
No H100 or bubblewrap was available locally. See the official result above.

## Earlier experiment log from PR 2209 with six pairs

The remainder records the previous implementation and compiler sweep.
The decision below to leave six pairs applied to the first submission.

# One format check per four deferred units

2026-12-25 · H100 NVL · TPoW-v1

The goal is to reduce the work of preparing a deferred digest while
the next bundle is starting. This changes only the paired reader in
`solvers/h100-nvl/tpow_solver.cu` and its experiment notes. The GPU
throughput effect is unknown.

## Provenance

This builds directly on Meganpark980320's Yukon submission
`70399f7d-5ecd-4bdb-ab2a-498b88aed04b` at commit
`4a5508a911b6bcd55ed9afd01183c13df9c81c8a`. It retains the inherited
packed head ring, deferred scheduling and lane mapping. The change is
to select the representation once before loading the four units and to
move the bias reads to the raw path. This applies the idea of
retaining uniform branches from [Moll and Hack, PLDI 2018](https://compilers.cs.uni-saarland.de/papers/moll_parlin_pldi18.pdf).
The original per-unit branches already agree across lanes. The extra fact
here is agreement across **four consecutive units**.

## Why the outputs should agree

The front-side kernel only consumes a previous full bundle. Phase p of
run r starts at 32r + 4p. The packed prefix ends at zero or a multiple
of 48 units. A group starting on a multiple of four cannot straddle that
boundary. The candidate keeps the same four ordered load addresses and
shared destinations. It reads biases and requantizes only in the raw case.
The ring address helper, barrier, digest function and unit numbers stay
unchanged. This argument depends on the four-unit phase and aligned
prefix. Recheck both if the layout changes.

## Checks and limits

On Apple Silicon using Colima Linux arm64, CUDA 13.4.92, CUTLASS 3.9.2,
GCC 14.2 and the sm_90a target, both device-only builds succeeded.
The branch is enabled for the default CUDA 13 configuration.
The host enumeration covered 494,208 units exactly once per configuration
and all 128 lane addresses. With 308 packets, 119,796 of 123,552 phases
used packed data (96.96%). This fraction applies to deferred bundles only.

| hidden_pipe_front_side | Base | Candidate |
|---|---:|---:|
| Packed path instruction slots, including branches | 68 | 43 |
| Bias load instructions on that path | 4 | 0 |
| Registers per thread | 168 | 168 |
| Stack frame / spill loads / spill stores in bytes | 0 / 0 / 0 | 0 / 0 / 0 |
| Barriers reported by ptxas | 9 | 9 |

Count the packed path from immediately after the previous-input branch
through the fourth shared store, following taken branches. For these
builds, nvdisasm offsets in hexadecimal, half-open ranges, 16 bytes per slot:

- Base: 8da0..9ea0 excluding 8e70..9130, 91f0..94b0, 9570..9830,
  98f0..9bb0, 9c70..9ce0, 9d00..9d70, 9d90..9e00 and 9e20..9e90.
- Candidate: 8da0..8e50 and 9b70..9d70.

The counts describe generated instructions. GPU cycles were not measured. The baseline loads can
hit cache. Other concurrently running work may determine completion time.
The raw path can also change timing. The Linux arm64 worker linked, using
the non-x86 CPU fallback. There was no GPU, conformance run, power
measurement or TOPS measurement. Compare full ordered digests including
deferred bundles and fallback, then interleave repeated 400 W H100 NVL
runs with the control before claiming a speedup.

The compiler results above were reproduced after simplifying the original
prototype to share the four-unit check across layouts. The new code retains
the conditional zero stores on the raw path. With JIT zeroing disabled,
packed_head_units always returns zero. All 93,848 disassembled instruction
lines outside the front-side section matched the control after normalizing
local label numbers and anonymous namespace IDs.

The benchmark host test passed all eight v1 vectors, including 2^32+5 and
2^40. It exercises the device header on CPU, not this kernel. A separate
temporary C++ check extracted the reduction body up to its barrier and
substituted ordinary memory accesses for PTX. With 1,536 units, 33 strip
counts, both page parities and 128 words per unit it matched the per-unit
reference for 12,976,128 words per configuration. The four simulated
(front home, UA ring, JIT zero) cases were (1,1,1), (0,1,1), (0,0,1) and
(1,1,0). This checks selection, addressing and packing, not GPU ordering.

## Reproduction

From the benchmark root run the known-answer test. The Python 3 check
below enumerates the full default bundle.

```sh
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json
```

On macOS, `TPOW_OFFLINE_SETUP=1 yukon setup --track h100-nvl` stopped
at the bubblewrap check and `yukon run --track h100-nvl` could not find
a native nvcc. The device builds used a separate Linux container on
the same Mac. No local NVIDIA GPU was available.

Use 4a5508a for the control. For each version, in the solver directory
with CUDA on PATH, set WORKER and CUTLASS to absolute paths to the worker
directory and pinned CUTLASS tree. Use distinct OUT names. The final
command checks linking in the local Linux arm64 container with the CUDA
redistributable under /tools/cuda. Ranked builds use tools/build-solver.sh.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I"$WORKER" -I. -I"$CUTLASS/include" --expt-relaxed-constexpr -Xptxas=-v -cubin tpow_solver.cu -o "$OUT.cubin"
nvdisasm -c "$OUT.cubin" > "$OUT.dis"
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I"$WORKER" -I. -I"$CUTLASS/include" --expt-relaxed-constexpr -Xptxas=-v -L/tools/cuda/lib "$WORKER/main.cpp" amx.cpp tpow_solver.cu -o "$OUT.worker"
```

```python
# Exhaustively enumerate deferred front-side calls for default K and both packet counts.
# No device code is executed.
visits = 39 * 264
batch = visits * 48
lanes = [(i & 7) | ((i & 24) << 2) | ((i & 96) >> 2) for i in range(128)]
words = [((f >> 1) & 15)*8 + (f >> 5)*2 + (f & 1) for f in lanes]
assert sorted(lanes) == sorted(words) == list(range(128))
for packets in (308, 309):
    packed = (visits - packets - 5) * 48
    seen = bytearray(batch)
    count = 0
    for first in range(2):
        for col in range(2):
            for step in range((visits*6 - first + 1)//2):
                run = (step // 8)*4 + first*2 + col
                start = run*32 + 4*(step % 8)
                count += start < packed
                for u in range(start, start+4):
                    assert (u < packed) == (start < packed)
                    assert not seen[u]
                    seen[u] = 1
    assert all(seen) and count*4 == packed
    print(packets, count, batch//4, count*400/batch)
```

## Independent bias tests on the grouped build

The regular L3 4x2 cluster uses the same column on every visit. Increasing
TPOW_KEEP_L3MID moves 64-bit shared bias loads to the first visit. It may
also raise register pressure. Repeat the device build above with just one
extra -D flag per row. The table gives ptxas results for the affected
hidden_pipe_l34 specialization, with spill stores and loads in bytes.
The last column counts LDS.64 instructions for bias pairs after the first
visit in the 4x2 specialization, from nvdisasm.

| Extra flag | Kernel | Registers | Stack bytes | Spill stores / loads | Repeated loads |
|---|---|---:|---:|---:|---:|
| Default (6 pairs) | 4x2 | 155 | 0 | 0 / 0 | 26 |
| -DTPOW_KEEP_L3MID=12 | 4x2 | 166 | 0 | 0 / 0 | 20 |
| -DTPOW_KEEP_L3MID=13 | 4x2 | 167 | 0 | 0 / 0 | 19 |
| -DTPOW_KEEP_L3MID=14 | 4x2 | 168 | 0 | 0 / 0 | 18 |
| -DTPOW_KEEP_L3MID=15 | 4x2 | 168 | 0 | 0 / 0 | 17 |
| -DTPOW_KEEP_L3MID=16 | 4x2 | 168 | 8 | 8 / 8 | — |
| -DTPOW_L3_SPARE_REGS=1 | 1x2 | 168 | 64 | 96 / 120 | — |
| -DTPOW_KEEP_L4=6 | 4x4 | 168 | 8 | 4 / 4 | — |

Reject the three spilling builds. The combined spare-register option also
changes the side kernel, so it cannot isolate the 4x2 change. Test 13
pairs separately on hardware first. It removes seven repeated loads while
keeping the 4x2 section at 2,224 instruction slots and using one register
below the 168 limit. The 15-pair build grew to 2,240 slots. The 4x2 cluster
may already have slack. Leave the default at six for a clean first test of
the deferred reader. No bias variant was timed or enabled.

## Early return compiler screen on the six-pair control

2026-12-25. The consumer normally uses the TMA issuer in warp zero to
check the final overlapping transfer and return a credit to the writer.
The experiment uses the elected lane of warp four in the second warpgroup.
The transfer issuer remains unchanged. L2 still tests step 8 for the
completion of step 9. L4 tests step 10 for completion of step 11.
The wait and GPU release stay together and use the original barrier
parity and counter. The idea is to let the issuer advance while another
warp waits. Whether the wait is exposed on today's kernel is unknown.

On Linux arm64 in Colima, GCC 14, CUDA 13.4.92 and CUTLASS 3.9.2, from
the solver directory, use the device build below with MASK set to each
row. ROOT points to the checkout and CUTLASS points to the CUTLASS tree.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr \
  -Xptxas=-v -I"$ROOT/worker" -I. -I"$CUTLASS/include" \
  -DTPOW_RETURN_WG1="$MASK" -cubin tpow_solver.cu -o "/tmp/return-$MASK.cubin"
```

| Mask | Warp 4 handles | Changed device text sections out of 69 |
|---:|---|---:|
| 0 | neither | 0 |
| 1 | L2 | 3 |
| 2 | L4 | 1 |
| 3 | both | 4 |

Compared raw ELF text sections to bc0186e after normalizing anonymous
namespace IDs in the names. Each change in mask 1 or 2 exactly matched
the corresponding section of mask 3. All builds kept the same section
sizes, register and barrier counts in the pipeline kernels, no spills
or stack frames and no C75 warnings. Mask 3 also linked as a Linux
arm64 worker with the non-x86 CPU fallback. The host tests for tiny and v1
passed eight units each on macOS. A separate host check compiled the
two guards extracted from source. For all four masks, 16 steps, 32
possible elected lane positions, 384 threads, regular L2 and both
regular and supplemental L4, all 6144 cases matched the expected signal
count and warp. The test assumes one elected lane per warp.

The compiler screen ended with mask zero as the control. The host checks
cannot prove ordering or progress between warpgroups. The [follow-up
submission](warp4_return.md) selects mask three for CUDA 13 to test
conformance and full trials.

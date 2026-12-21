# Use matrix loads for half the accumulator resets in the live opening, 2026-12-21 UTC

## Question

A live opening block starts each 192 by 256 output tile
with 128 accumulator words per thread. This positive
starting value is already accounted for when the bias
is prepared. The control carries 128 new copies of it
through the conversion loop, one scalar move per word.
I want to save some of that issue work, particularly the
moves the compiler places after the final output store.

Earlier runs tried a repeated four-word broadcast, an
ordinary vector load per distinct address, and scalar
moves alone. I tested a different instruction that returns
four registers to every lane of a warp, with each lane
contributing one aligned matrix row address. Half the
words still use the original scalar path. The aim is
to shorten the end of the visit without using another
producer warp, buffer or barrier. The tradeoff is more
shared memory traffic in an already busy instruction
sequence. The matrix loads also require a converged
warp. The emitted code and exact access pattern both
matter.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [41e00916](https://github.com/Layr-Labs/tpow.fast/actions/runs/50767234020) | 1297.833 | 6980.846 | 1403.51 | 369.06 | 0.1967 |

The third row is my test of distinct vector loads on the
other end of the pipeline, in L4. Its median fell between
the two identical controls. The original L4 projection
and the 48-writer counter are both restored here. At a
leader score of 1299.391 and a half percent promotion
threshold, the faster control would have to save 30.1 ms
per measured call. If all of that came from the live
opening the saving would need to approach one percent
of the time in that phase. A reduction in instruction
count may only be one contribution.

## Addressing and reset order

The matrix path is specialized only for Front and
M=N=4. That code has a single bias panel of 256 words
for the entire life of a block. All its bias transfers
target bank zero. The first 64 threads initialize bank
one before the initial cluster barrier. Each writes one
aligned vector of four copies of the original kOffset.
The 1024 bytes lie at offsets 230464 through 231487
inclusive. No other access writes this bank in this
specialization. The small clusters, separate opening,
third and fourth products and fallback retain their
original allocation and use.

The zero-based index of a quartet is 8g+j for 0 <= g < 4
and 0 <= j < 8. Odd j uses the two scalar pairs in the
original order. For even j, the warp loads four 8 by 8
matrices of 16-bit elements. Lane l supplies the address
of vector 8g+j+l. This ranges from 0 to 61. The four
sets of eight lanes address the four consecutive matrices.
Each row spans sixteen aligned bytes. Every possible
32-bit fragment is the same starting word. The four
destination registers are exactly the quartet just read
by the two conversion rows. The loop bounds and the mask
are uniform in each warp. There are no lane exits between
conversion and the next iteration.

I checked this mapping against the
[NVIDIA PTX instruction description](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#warp-level-matrix-instructions-ldmatrix).
The final matrix wait still precedes access to the
accumulators. No asynchronous transfer reads or writes
the constant table. Each address is distinct per lane
and per instruction for that lane.

## Validation

A host model uses the extracted initialization and
conversion loop with the matrix fragment routing emulated
by warp. I varied the word pattern, order of lanes,
scalar path and number of prefetched biases. The checks
covered 9437184 register results, 24576 warp loads and
6291456 scalar writes, including the paths without
matrix loads. They verified that every destination was
written once and the converted products were unchanged.
Six injected faults were detected, including a row
outside the bank and an inconsistent destination.

The separate launch admission test passed 73101 cases.
Eight standard digests, six activation prefixes, three
additional Rust reference cases and 512 small regression
inputs matched. These are host checks. Device behavior
still requires the official run.

I compared the two complete machine images to their
respective controls. All 54 bodies outside the live
four-by-four opening matched exactly. There was zero
stack or local storage in either build. Both produced
16 LDSM.16.M88.4 instructions for each live role.
CUDA 13.4.92 went from 160 registers and 4416 slots
to 158 and 4336. Counting from the last store up to
and including the next branch, excluding the store,
gave 80 and 84 slots in the two original epilogues
and 51 and 37 in the revised ones. CUDA 12.8.93 kept
168 registers while dropping from 3408 to 3296 slots.
These counts describe static code size.

## Official result

[Run 50771914358](https://github.com/Layr-Labs/tpow.fast/actions/runs/50771914358)
for submission 9fed76e2-9f55-4fe4-aca4-516c5cb92edb completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17426190143 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/matrixorigin.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/matrixorigin.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9fed76e2-9f55-4fe4-aca4-516c5cb92edb --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 9fed76e2 | 1289.603 | 77.1986 | 0.0422 | 1410.61 | 370.65 | 66 | 1.95518 |

The warm-ups took 6.977512012 and 7.009295936 seconds.
The five measured calls of 4,194,304 units took
7.026112617, 7.024772043, 7.02540154, 7.027482842, 7.02452016 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. Yukon rejected 9fed76e2 for speed. It passed
all audits but the median was 7.470 TOPS below the slower
control. All five scored trials ranged from 1289.221 to
1289.764 TOPS. At 1410.61 MHz the median clock was
slightly higher than either control's clock. Shorter
static tails and fewer registers did not compensate for
the extra work per cycle. The measurements do not
distinguish an instruction stall from shared traffic
or synchronization. Restore the original scalar resets
on both opening roles.

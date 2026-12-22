# Give the sixteen L4 reset vectors independent shared addresses, 2026-12-21 UTC

## Why test another accumulator reset

On the promoted L4 schedule the three warpgroups finish
the projection, return the second shared buffer and add
sixteen partials to the global result. They also prepare
128 accumulator words per thread for the next visit.
The source alternates scalar resets with loads from one
aligned vector, as in dadon's fa7fc20d. The compiler
eliminates repeated reads of the same four words and
inserts register moves to reproduce them.

In both local builds of the control I found only two
LDS.128 instructions after the first projection IGMMA.
That left 93 instruction slots between the last reduction
and the loop branch, including the branch. This is worth
isolating because the measured closing pair is sensitive
to exposed delays. The earlier attempts 5b8eb464 and
b8d9a047 combined 32-vector resets with other changes.
4444a25c tested an alternating reset outside the projection.

I have kept the existing 50 percent split on L4 and changed
the addresses of the repeated vectors. My target is to
save a portion of the last hundred issue cycles. This is
only one part of the closing cost. At the current mark of
1299.391 TOPS even the fastest control has to cut about
30.1 ms per measured call to reach promotion. Any bank
serialization or extra waits could erase the savings.

## Baselines

My control integrates [the promoted cache changes](https://github.com/Layr-Labs/tpow.fast/pull/741)
and [persistent channel ordering](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I matched the ten solver
sources to the archived manifests of 327415e6 and 79313c3c.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [7f8f9354](https://github.com/Layr-Labs/tpow.fast/actions/runs/50765578348) | 1253.980 | 7224.976 | 1448.52 | 354.17 | 0.3740 |

These are official H100 NVL runs at 400 W with CUDA 13.4
and driver 595.112.07. I reverted the late requests of
7f8f9354. That version shortened the code while losing
43.093 TOPS even to the lower identical control. All
early copies, commit ordering and the two physical
return generations per shared slot stay as in the
faster controls. Only official timings can tell whether
the shorter reset actually helps.

## Shared memory and coverage

In the routed regular L4 block a column is stationary.
Its bias arrives only on the first visit and always
goes to bank zero. Each of sixteen lanes writes one
aligned uint4 of the initial accumulator constant into
the first 256 bytes of bank one. Setup finishes before
the existing cluster barrier. This is ordinary shared
storage with no writes to these words in the loop.

* The first bias bank starts at 229440 bytes. The new
  interval is [230464, 230720). The head barrier begins
  at 231488. Total allocation remains 231520 bytes.
* For every multiple x of eight from zero through 120,
  the destination at x reads the vector at index x/8.
  The other four words of each octet use the existing
  scalar code. Four vectors are requested between the
  last projection commit and the dependency wait and
  twelve in the reduction portion of the source.
* Moving columns still use both bias banks. They never
  run this initialization or the new loads. All other
  paths preserve their original behavior. Bias, packing,
  reduction targets, input generation, arithmetic, page
  ownership and recovery stay the same.

## Checks

I compiled seven choices of initialization, distinct
addresses and volatile qualifiers in the small CUDA
13.4.92 build. With eight aliased addresses the compiler
generated twelve loads. Four aliased addresses led to
eight. The sixteen distinct vectors let six of the
twelve later loads issue before the first reduction.
The volatile version concentrated all twelve after the
first reduction. I selected independent addresses with
the original nonvolatile PTX.

In the full CUDA 13.4.92 worker, counting from the first
projection IGMMA through the loop branch, the sequence
fell from 182 to 140 native slots. The suffix after the
last REDG fell from 93 to 49. LDS.128 went from 2 to 16,
with 16 partial reductions and 162 registers unchanged.
CUDA 12.8.93 went from 184 to 142 slots, 93 to 49 on
the suffix and 163 to 164 registers. Both builds retain
all 54 other bodies byte for byte, zero stack and zero
local storage. These are static counts.

I extracted the initializer, offset calculation and
both reset loops into a checked C++ model. I tested
the live constant and generated words over different
aligned bases, including the scalar and register paths.
I checked 32768 complete resets, or 4194304 accumulator
words, plus untouched regions, initialization guards
and exact single coverage. Six injected faults were
caught. The source matched the control after reversing
only the initialization and the three address expressions.

Independent checks also passed 73101 admission cases,
eight standard digests, six activation prefixes, three
Rust reference cases and 512 small regression inputs.

## Official result

[Run 50767234020](https://github.com/Layr-Labs/tpow.fast/actions/runs/50767234020)
for submission 41e00916-3450-4e3a-b80a-98f9e28262bc completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17422444203 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/resetvectors.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/resetvectors.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 41e00916-3450-4e3a-b80a-98f9e28262bc --timeout 180m --json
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
| 41e00916 | 1297.833 | 77.6913 | 0.1967 | 1403.51 | 369.06 | 66 | 1.95521 |

The warm-ups took 6.941700592 and 6.959529133 seconds.
The five measured calls of 4,194,304 units took
6.98998309, 6.980846282, 6.976243452, 6.982848413, 6.978853621 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The official service rejected 41e00916 for speed.
The median was 0.760 TOPS above the slower setup-only control
and 2.414 below the faster. All 7,182 audited units passed.
The reduction of 42 native instruction slots in the closing
body did not produce evidence of an improvement beyond run
variation. Retain the original shared address pattern for
the next scheduling experiment.

# Combined full-grid and dispatch changes, 2026-12-20 UTC

I combined [the transfer index and input changes](embeddinghalves.md),
[descriptor and mask work](descriptors.md), [batching and
returns](returnflags.md), [projection layout](finalpairs.md),
[activation and bias loading](turnsloads.md), [shorter
grid steps](finergrids.md) and [the side stream](sparepage.md).
The baseline was 84da8b30. The alternate two-issuer test
336ee697 is a separate branch. The goal was to recover
part of the roughly 93 ms from the baseline to promotion by
cutting repeated instructions, reducing unused work in the
last grid and hiding the model repack behind the input.

On the Broadwell host with CUTLASS 3.9.2, both CUDA toolchains
built 22 functions without spills. The main repeated sequence
on CUDA 13.4.92 went from 693 to 452 ordinary slots and from
722 to 524 on projection. The host matched 512 public outputs.
The combined changes were tested together, so this run cannot
attribute any time to a particular change. Yukon returned
HTTP 404 on three cancelled formal references. I removed
only those formal links and retained the source credits in
the public note. The archive digest was unchanged. My retry
used the original request key and the service recorded 17
declared dependencies.

## Official result

[Run 50568761939](https://github.com/Layr-Labs/tpow.fast/actions/runs/50568761939)
for submission 6afb50d7-bf5c-47e8-a069-1625a110c61f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17342725473 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/partialgrid.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/partialgrid.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 6afb50d7-bf5c-47e8-a069-1625a110c61f --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 6afb50d7 | 1256.893 | 75.2405 | 0.7298 | 1384.13 | 354.92 | 65 | 1.97447 |

The warm-ups took 7.1221693 and 7.153997769 seconds.
The five measured calls of 4,194,304 units took
7.18472647, 7.21584344, 7.237373441, 7.194384654, 7.208232433 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

**Yukon rejected this entry on score.** The median of
7.208232433 seconds is 12.991 ms slower than the parent,
a loss of 2.269 TOPS. About 106.144 ms remains to the
1,275.678 threshold. The product of median clock and
median time rose from about 9,965 to 9,977 million cycles.
These estimates use separately aggregated samples. They
are not cycle counters. The median clock differed by
less than 1 MHz and median power increased by 1.20 W.
There is no evidence for a speed improvement from the
combined reduction in static code. Leave the primary
source unchanged. The separate w1036 candidate adds
weight reuse and a new order search with its own tests.

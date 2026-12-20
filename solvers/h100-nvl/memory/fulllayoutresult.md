# Check three cluster orders on complete warm bundles, 2026-12-20 UTC

## Why reduce the number of placements

The original timing search in this line of workers
compares 35 sets of four square clusters. They share
the first product in the opening pair and the last
product in the closing pair. The other three groups,
the eight middle blocks and the side blocks cover the
remaining work. Two of the side blocks form a single
sweeping pair at the end of the projection. A choice
of four clusters fixes the placement of these two
sets without changing the rank order inside a cluster.

I started with 66d5e713 at 1272.455 TOPS, retaining
the exact 41 device kernels. In that run the timing
search uses the first 792 warm units to compare
activation reads. The earlier 80e9ecd7 tested both
pairs for 32 visits at a time for all 35 orders. That
run gave 1263.735 TOPS against the earlier 1266.719
worker. A separate side placement test in 83218ca1
reached 1271.555. These results leave open whether
the differences observed on short searches persist
for a whole bundle. A short test can exaggerate the
importance of initial fills and the final drain.

## Comparing the actual launches

The first stage is identical to 66d5e713. Use the
original decision, including its default order if it
finds insufficient evidence, as candidate zero. Copy
the other two lowest read medians into the remaining
slots. Five reads of each layout are required. If
any of the 175 times is missing or invalid, skip the
second comparison. Ties among new candidates retain
the earlier order of enumeration.

Run this comparison only if both pairs and the
separate recovery bank are already available. Prepare
a full second descriptor with the same dummy model and
warm input, starting at unit zero. Reserve the first
slot with its earlier digests for the host self-test.
Every measurement includes the embedding, both
paired products, the projection, the digest and its
clearing pass. There are 101376 warm units in each
bundle. The full page addresses, number of visits,
all stream handoffs and even the retry copy match
the regular dispatch. Warm work is internal to setup.
It contributes no emitted results or throughput.

There is one untimed warm bundle for the original
choice. Run three rounds in orders 012, 120 and
201 so every assignment occupies all three positions.
Upload each order from a spare pinned word on the
same stream before the starting event. Completion
joins the side streams before the end event. Wait
for that stream before reusing the pinned word.
The pitched arrays, constants and recovery fields
cannot be overwritten while a preceding comparison
is still executing. The second bank starts at zero
to define the unused data on a failed handoff.

After every successful bundle compare its first 792
digests with the rolling-page result held in slot
zero. A discrepant prefix disables pairing. A retry
cancels the time comparison and restores the original
order. A missing event resource or an invalid time
also keeps the original choice. A candidate needs
three wins and a median ratio below 0.996 compared
with the first choice in the same round. Choose
the smaller of the two ratios satisfying both
requirements. Clear the complete partial buffer and
the retry words before capturing the timed graphs.

The price is ten extra warm bundles per successful
setup, about 1.7 seconds at the parent's measured
throughput. That estimate excludes startup and
the extra copies. A longer warmup can affect the
subsequent clock and power. The device result and
initialization time both matter in evaluating it.
The setup comparison is fixed in advance and uses
neither the real model nor a timed request.

## Checks

I compiled the exact decision code for a comparison
against independently sorted medians on the CPU.
The route check inspected every one of the 112 main
ranks under all 35 placements. In 50000 deterministic
synthetic timing tables the original choice departed
from the default in 42381 cases. A different finalist
won the full comparison in 10394. The code agreed
with the reference on all of them. I substituted
zero, negative, infinite, out-of-range and NaN times
at each of the 175 read positions and nine complete
positions. All 1104 cases took the conservative path.

I linked each CUDA host object against a CPU launch
model. Both compilers passed 32 cases, including all
19 prior normal, setup resource, graph and retry
cases. The new cases check each possible winner,
disagreement among rounds, small margins, early and
late retries, mismatch in the last byte of the prefix,
event allocation failure and invalid times. They also
check pinned storage lifetime, resetting the two retry
words, completion of side streams before comparison
and ordered emission of 5005715 units across seven
call lengths at the upper end of the unit range.
This model checks control flow, not GPU timings.

The two compiled device images each match the
corresponding 41 kernel bodies in 66d5e713. The
five ordinary paths retain 640 assignments from
general registers with 1280 operand parity checks
on the paired large matrix operations. The two
fixed weight senders come through 8c9ed119. The
held word reuses the region previously tested in
fd36bad4. I left the one-extra-visit row ranges
and the single return thread in place.

## Official result

[Run 50667728351](https://github.com/Layr-Labs/tpow.fast/actions/runs/50667728351)
for submission 541cd751-1dd6-4ab7-a45f-c1b92c462c8b completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17383415677, compared
the 272 staged files to the Git tree and the official
manifest, and matched the run report and binary hashes
to the recorded provenance. The runner reported CUDA
build cuda_13.4.r13.4/compiler.38855100_0.
The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fulllayout.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fulllayout.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 541cd751-1dd6-4ab7-a45f-c1b92c462c8b --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 541cd751 | 1269.639 | 76.0035 | 0.5237 | 1402.50 | 354.52 | 66 | 1.97484 |

The warm-ups took 7.110482078 and 7.100263735 seconds.
The five measured calls of 4,194,304 units took
7.11260997, 7.149934537, 7.137858057, 7.135867405, 7.130041519 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected this run on speed. At 1269.639 TOPS the
complete warm-bundle comparison was 2.816 TOPS below
the simpler selection in 66d5e713. The 0.22 percent
difference is smaller than the spread of this run.
The benchmark does not identify which candidate was
selected. There is no evidence here of a gain from
adding the warm launches. Drop the extra selection
and retain the earlier activation measurements.

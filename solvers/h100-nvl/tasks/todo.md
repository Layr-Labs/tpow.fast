# Single-pass model expansion for H100 NVL

- [x] Read the contract, memory, worker ABI and live solver at fdb2f20. Check the untouched workflow and host vectors.
- [x] Generate the canonical and VNNI models together on AMX-assisted calls. Preserve the GPU-only path, warm-up self-check, exact bias folding and stream ownership.
- [x] Compare all six parameter arrays with separate reference generation. Exercise the emulated CPU suffix, high counters, host vectors and CPU harness.
- [x] Transpile the updated CUDA model kernel to Metal. Compare every generated buffer and test exact end-to-end digests using a portable Metal matrix kernel.
- [x] Check the archive and record measured outcomes, limitations and provenance. Recheck the ranked workflow and submission requirements.

## Hypothesis

Eliminate one duplicate SHA-256 compression per model block and twelve kernel launches when the AMX path runs. Two destinations share the generated words before they leave registers. This affects model startup only. The competing cost is less contiguous GPU stores and a dependency before the host copy. Check device timing separately.

## Review

All three models and seven reference digests passed on the host and with Metal. The Rust suite passed 71 tests. The ranked workflow needs Linux, bubblewrap, CUDA and the H100 runner. See memory/dual-model.md for the commands and scope of each check.

# Ranked solver cleanup and redundant work

- [x] Trace the fixed H100 build, input and output layouts, runtime fallbacks and test callers.
- [x] Remove retired embed and projection alternatives. Share packing and multiply helpers without changing active arithmetic.
- [x] Eliminate redundant distance work, repeated batch setup, and unnecessary clears. Preserve the final projection reductions and every live synchronization edge.
- [x] Share the existing model expansion across both paths. Preserve linear GPU-only stores and compare every generated word in both modes. Target six fewer launches per GPU-only seed.
- [x] Check the reduced paths against the prior mapping, all batch tails, host and Metal digest cases, and archive constraints. Log verified facts only. Keep the candidate local.

## Acceptance checks

Retain CUDA graph and portable cluster fallbacks, the optional CPU implementation, and exact 64-bit counters. Require one writer per intended byte and complete coverage of the lower distance triangle. Count removed work separately from speed. CUDA execution and performance require native hardware.

## Review

Host checks verified the schedule, stage reuse, weight layout and serial digest
phases. The translated Metal expansion matched the reference in both modes.
Both host vector sets and 71 Rust tests passed. See memory/README.md for
counts and reproduction. The native build is blocked by missing nvcc. CUDA
launches and ranked performance remain unverified. No submission was made.

# Search for 10% more throughput

- [x] Set the target against 1269.331 TOPS and check the measured tile and power budgets. Rule out repeated cluster and graph experiments.
- [x] Measure the current one-axis channel order on complete seeded W1..W4 matrices. Try joint ordering using W rows and the following matrix's input columns. Verify every permutation, its induced bias and the following layer's gather.
- [x] Screen the switching hypothesis against a lower bound from nearest neighbors, including an optimistic unconstrained order. Count scoring objectives separately from board power.
- [x] Bound further accumulator savings by sweeping every low 21-bit offset for the actual K32 traces. Check the sweep against direct popcounts.
- [x] Check whether a single alternative byte encoding and one exact sparse dot product can represent a full-rank affine layer. Test rank and zero counts on the three seeds.
- [x] Keep changes to the ranked path only if evidence justifies them. Record tests, failed leads and remaining native measurements.

## Acceptance criteria

A 10% gain means 1396.2641 TOPS. At constant power it needs 9.09% fewer joules per unit. Test exactness with independent decoded matrices and end-to-end digest cases. A Hamming proxy can reject a proposed mechanism within its model. It cannot certify GPU speed or energy. No publication.

## Review

The target remains open. On the host, the joint order saved about 0.46%
of modeled transitions. A relaxed bound left less than 1.09% on that
metric, and the per-layer accumulator sweep left under 0.08% on its
own metric. All twelve sampled matrices passed the rank check. The
single-product sparse recoding is ruled out for the full input cube under
the assumptions in memory/README.md. The new tests live below tests/ and
leave the production path unchanged. No ranked run or submission.

# Remove repeated work inside K256 stages

- [x] Trace the two-slot WGMMA schedule, head scratch reuse, consumer release gates and producer lookahead.
- [x] Commit both K128 halves together in regular layers. Keep the two-commit head and its early half release. Test the maximum outstanding groups at every slot reuse.
- [x] Reuse each tile's producer addressing across the K loop. Preserve lookahead, parity and transaction counts for full and short grids.
- [x] Verify schedule cases, digests and packaging. Log operation counts, compilation limits and throughput uncertainty.

## Acceptance criteria

Preserve the order and operands of all 128 K32 products per output. No buffer
may be overwritten before all three consuming warpgroups retire it. Reduce
regular commits by half without a new runtime branch in the WGMMA sequence.
Check every transfer for the main, fallback, middle and side grids. Keep local.

## Review

The three regular layers now issue one commit per K256 stage. The head
retains two. The producer uses the existing tile for 15 stages and builds
the default cache policies once per block. The sanitized schedule test,
host K-loop simulation, old-wait negative control, digest tests and V1
vectors behaved as expected. The native build stopped at missing nvcc.
See memory/README.md for counts and remaining hardware checks.

# Search beyond same-width sparse recoding

- [x] Review the existing one-product proof and the research notes on byte overflow. Set the target at 1,396.2641 TOPS before any overhead.
- [x] Allow extra input lanes for 2:4 sparsity. Check certificates for local encoders and compute the limits of the argument.
- [x] Evaluate adaptive K pairings for Strassen. Let each pair choose its sign and best byte window. Test the cost of explicit overflow corrections on real V1 matrices.
- [x] Verify the screens against exact small cases. Record assumptions, failed leads and unresolved cases in memory. Keep the ranked path unchanged unless a credible candidate emerges.

## Review

The tests rejected adjacent three-to-four sparse recoding on 12 matrices
and put the ideal direct Strassen correction model below the 10% goal on
the public seed. A separate exact count addresses independent uniform
matrices, with no probability claim about the seeded PRG. See
memory/recoding.md for reproducible commands, assumptions and exclusions.
The production solver is unchanged this round. No H100 result or submission.

# Adaptive Strassen with shared corrections

- [x] Derive a byte-only correction that shares the double-overflow work and check every pair of 9-bit operands.
- [x] Test cross-product sharing and adaptive subsets of the seven wrapped products with exact rank checks. Compare with the 10% budget.
- [x] Verify on the V1 model, check the repository and record limitations and reproducible results.

## Acceptance criteria

Require exact preactivation sums and digests. Count all recurring products
including repairs. Keep the experiment in tests unless it beats the dense
work budget and hardware tests support it. No submission.

## Review

Folded corrections produced exact results on the M2 Max. The 128 masks,
observed weight certificates and cross-K rank bound exclude the target
under the models documented in memory/recoding.md. Address and undefined
behavior sanitizers passed for the weight check. Both Metal readers passed,
and the deliberate half-carry error was caught. Repository checks passed.
No change to the ranked path in this experiment and no H100 measurement
or submission.

# Reduce recurring cluster releases

- [x] Derive the overwrite dependency for each K256 sender from its multicast destinations. Compare request counts, release fanout, source bytes and peak sender load against the current schedule.
- [x] Implement whole activation panels with matched empty-barrier counts. Keep weights, projection scratch, bias and fallback grids exact.
- [x] Check remote coverage, barrier phases, early/late releases and short grids. Run host and Metal regressions and log limits and the performance hypothesis.

## Acceptance criteria

One activation writer per byte on every receiving CTA. Each producer must
hear from every CTA it may overwrite, exactly once per slot, even across a
change in retained operands. Keep the two-slot WGMMA waits intact. Treat a
barrier or TMA issue reduction as a source count until verified on Hopper.
Keep this experiment local.

## Review

The two-sender schedule reduces modeled copy issue and empty arrivals while
keeping the requested bytes equal. Sanitized schedule and routing checks
passed, and three injected errors were detected. All host and Metal digest
checks passed. See memory/README.md for the primary counts, load imbalance
and missing H100 validation. No submission.

# Retry the failed H100 NVL benchmark

- [x] Check the failed workflow and reconcile the live READY deadline with the checkout.
- [x] Remove the inherited startup pause, preserve the original dual writer and both K256 improvements, and retest the package.
- [x] Review the public note and dependencies, submit once and verify the resulting tracking link.

## Acceptance criteria

No deliberate startup delay. Preserve dummy warmup and the CPU self-check.
Publish only the selected solver tree with the previous submission credited.
Record local GPU limitations and distinguish the queue from a ranked score.

## Review

Yukon recorded 12 dependencies for submission 33017fc3. PR 272 at
d976fe9e matched all 35 local files byte-for-byte before this log update.
The ranked benchmark is GitHub Actions run 50420980088.

# Measure PR 272 and remove the largest avoidable cost

- [x] Monitor the ranked worker and inspect its compiler, conformance, trial and telemetry evidence.
- [x] Quantify the gap to the current frontier. Separate clock and throughput effects and identify actionable repeated operations.
- [x] Implement and test a focused follow-up, document the measurements and any unresolved hardware checks. Check the outcome of each authorized experiment.

## Acceptance criteria

Use only the runner's recorded statistics for ranked claims. Identify
where a CPU or Metal measurement cannot represent Hopper execution. Keep
the retry reproducible at its published commit and check the new diff.

## Follow-up design after telemetry

The submitted solver passed all checks but lost 7.28% versus the promoted
score. Compare a balanced eight-sender mode with a four-sender mode whose
activation duties alternate between pipeline slots. Use four equal sends
on the middle and portable grids. With authorization for multiple
submissions, compare fixed configurations over full official trials in
place of dummy timing. No timing branches in the worker.

- [x] Compare equal slices across all columns against PR 272. Hold regular commits, prefetch, CPU admission and initialization fixed.
- [x] Select the next one-factor contrast from the measurements. Verify source deltas and exactness and monitor through scoring.
- [x] Keep the fastest verified configuration locally. Record residual uncertainty and the gap to the frontier.

## PR 274 finding

Equal slices recovered 1.25% and still trailed the frontier by 6.11%.
Test two K128 commits next, keeping the PR 274 activation layout fixed.

## PR 277 checks and remaining diagnosis

- [x] Widen array-size arithmetic reported by CodeQL in the two host test headers and rerun the callers.
- [x] Verify dispatch, conformance, audit and telemetry for PR 277. Compare against 274.
- [x] If the gap remains, isolate the producer cache policy lifetime while preserving the explicit cluster synchronization. Check hardware results before selecting the local settings.

## Coordinate reuse comparison

PR 280 passed CodeQL and the full GPU run, but rebuilding cache hints
did not recover throughput. Compare directly against PR 277 again.

- [x] Remove the stage-zero choice between two coordinate sources. Recompute the producer tile from its actual iteration.
- [x] Check the one-stage lookahead and last issue for each launch shape. Repeat host checks and validate PR contents and official results.

## Readiness-only control

- [x] Verify every original PR 230 production input. Remove only the startup pause and its unused includes. Keep all later experiments recoverable.
- [x] Repeat host vectors, model checks, test regressions, package and remote source verification.
- [x] Compare the official sustained result with PR 283. Attribute only the total difference across the intervening edits, without inferring which single instruction changed.

## Synchronization isolation

- [x] Apply only the explicit cluster acquire and release qualifiers from PR 283 to PR 286. Verify exact source delta, correctness checks and ranked artifact.
- [x] Compare against both PRs. Separate trial-level evidence from any claim about specific instructions or latency.

## Separate barrier roles

- [x] Keep the explicit producer empty-slot acquire and peer release. Restore the original receiver waits from PR 286. Verify the only production difference against each control.
- [x] Check the same local tests, audit and rank. Select the local version from the evidence.

## Review of the ranked comparisons

The two producer-side PTX qualifier edits reproduced 62.660 of the
69.552 TOPS lost with all scope edits applied. The consumer change
alone was not benchmarked against the original producer. Neither
specific instruction latency nor a general synchronization proof
follows from these runs. Source and tests were restored to PR 286
and checked against its published blobs. All later results are in
memory/README.md. The best median of 1253.366 is below 1269.331.
The 10% target remains unmet. No H100 job is pending.

## Side-grid private weight transfers after PR 286

- [x] Recheck the ranked rules, PR 286 code and experiments, and exclude prior work on late releases and accumulator initialization.
- [x] Keep the existing global pack and the main/middle paths. Issue one unicast 3D load for each pair of side weight panels. Preserve all barrier scopes and computed results.
- [x] Verify all panel addresses, all legal lengths, retained weights, projection scratch, WGMMA offsets, counter tails, and archived controls. Count removed copy issues separately from bytes.
- [x] Validate the worker with available tools, record limitations, and retain only supported improvements.

Hypothesis: on 1x2 clusters the issuer processes a private 64 KiB of
weights per active stage. One strided tensor load can replace two bulk
copies. A 1% throughput gain would need about 72 ms per ranked trial,
or roughly 30 ns per side-block stage that loads weights. If the side
grid is already hidden by the main grid the savings can be zero.

### Review

All 39 submitted files matched the locally tested package. The 3D
load passed the hardware checks. Saving 28,534,848 issue instructions
failed to change throughput beyond noise. PR 367 was rejected on
score. The control remains PR 286. No change to benchmark rules or
worker timing.

## One accumulator fence per hidden tile

- [x] Check the same-shape SS accumulator rule and screen for overlapping experiments.
- [x] Move only the register lifetime markers to tile boundaries. Keep memory fences, commits, partial waits and releases unchanged.
- [x] Instrument the actual inner loop on the host. Require one register fence, 128 MMA operations, 32 commits and safe retirement on every path. Test that premature accesses fail.
- [x] Check the diff against PR 286 and run the schedule, vector and package checks. Measure one isolated ranked comparison if clean. Retain the change only with convincing evidence.

A full GPU schedule executes 331 grids, four hidden layers, 132 blocks,
128 tiles and three groups per tile. The proposal removes 15 of 16
register fences in each group. This count cannot establish a timing gain.
The controlling measurement is audited end-to-end throughput against
1253.366 TOPS and the 1269.331 historical promoted reference.

### Review

The register-only ordering argument passed host and device checks, but
the compiler logged C7519 twelve times versus zero on the control.
PR 386 measured 1141.713 TOPS (-8.91%). The score was rejected. Restored
PR 286 and its submission files. See memory/README.md for the two build
log checks, energy calculation, instrumented test and official run.

## Three-row main clusters

- [x] Screen previous experiments and compiler diagnostics. Construct six 16-block clusters covering six rows by 16 columns.
- [x] Partition two X and two W panels per consumer with one X and one W instruction per sender when both operands are loaded. Bound all transmitters at 33 KiB before bias.
- [x] Verify row and column coverage, every copy range, peer dependencies, retained panels, stage accounting, projection scratch, tails and portable fallback. Inject faults to verify rejection.
- [ ] Run host, Metal, package and available build checks. Evaluate the H100 candidate in isolation if the static checks pass. Record the measured limits and retain only supported improvements.

For the first six clusters, three activation rows and six weight columns
replace two rows and eight columns. Match each row to its own multicast
mask, and each column to a second mask. Leave cluster seven, mid, side,
portable mode, register fences and pipeline timing unchanged. Acceptance
requires a bijection for all tile lengths, no duplicate payloads or
unreleased senders and a comparison with the PR 286 worker.

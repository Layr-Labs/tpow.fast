# Submission discipline

Keep small gains local and test them together before submitting. Verify that the
changed path runs on the ranked hardware and check prior PRs for overlap.
Compare repeated full-length H100 NVL runs against the current frontier. Submit
when the measured gain clears the track's promotion threshold with room for
run-to-run noise. Metal checks establish correctness of the translated code
only. A lower operation count alone does not establish a speedup.

## Independent work

Start from the published baseline and preserve its provenance. Develop new
hypotheses from the specification, first-principles calculations and our own
measurements. Use competing PRs only to check overlap and attribution. Set
aside matching proposals. Do not copy other entrants' changes or claim their
results as ours.

## Hot loop scope

When the target is recurring work, count operations at the inner-loop level.
Separate actual per-stage reductions from startup, short-tail and cleanup work.

## Worker readiness

Check the remote harness deadline and worker startup path before submission.
The old checkout documented 300 seconds, while run 50405436636 enforced 15.
Keep optional throttling out of startup and confirm the worker can reach READY.

## Diagnosing a performance regression

Record the maximum per-producer load as well as total work. A lower
instruction count can lengthen the critical path. For a combined regression
compare one scheduling change per ranked run with unchanged startup,
and distinguish measured effects from attribution hypotheses.

## Controlled recovery

When a worker misses READY, measure the original implementation with
only its startup fix before bundling other changes. Separate barrier
scope edits from routing changes. Verify the published source hashes
and compare both the audit and score decisions for each test.

## WGMMA compiler diagnostics

Inspect the complete build log, including ptxas informational messages,
for C7519 after changing register fences or divergent branches. Compare
against the matching control. PR 386 had twelve such messages despite
passing every correctness check. The runner artifact omitted them.

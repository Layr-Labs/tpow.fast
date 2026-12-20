# H100 NVL judge comparisons starting 20 December 2026

I used the promoted f7d06cb worker as the original control. Each ranked run uses the unmodified h100-nvl profile. Local host verification uses the shared header and both vector suites with eight digests each in an offline ARM64 Linux container. The local CUDA compiler targets sm_90a. The actual benchmark is built separately by the judge. When hardware testing is limited to the judge, the candidate has no local benchmark score. Candidate and prior worker scores are separate observations.

```sh
src=solvers/h100-nvl
TPOW_HOST_CXX=1 bash tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 bash tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=auto bash tools/build-solver.sh "$src" sm_90a /tmp/solver
cuobjdump --dump-resource-usage /tmp/solver
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file solvers/h100-nvl/memory/submission-note.md --dependencies-file solvers/h100-nvl/memory/submission-dependencies.json --json --idempotency-key "$unique_request_id"
```

The request ID is a fresh UUID per distinct upload. For the actual benchmark use the source, public note and dependency declaration from the corresponding submission. Host tests used unchanged common files when only the kernel changed.

## sn2

20 December. This is the sn2 worker from g16 in [the EPYC 9654 comparisons](epyc9654-dec20.md). The source hash 27ed2aae3edb64f16a1898c9366e4ab612203175b923dc171283c736d8805c41 matched the sm_90a build. I ran both host suites again and both passed. The supplemental work for the final pair now reverses the column traversal every other row to retain its final two weight stages across the row boundary. All three large boundary streams and both 2097152-unit worker runs matched. Relative to the previous ranked candidate, the two differences of +1.146 and -0.033 TOPS were inconclusive. The comparison against the unchanged promoted solver was positive in both orders. The full ranked comparison will determine whether this saves time beyond the shorter test.

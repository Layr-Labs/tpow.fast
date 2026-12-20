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

[c71f625a on 2026-12-20](https://github.com/Layr-Labs/tpow.fast/actions/runs/50663813378) used the H100 NVL at 400 W, driver 595.112.07, CUDA 13.4.92. Official 1273.767 TOPS (76.251% of dense peak). Measured trials in order were 1272.932, 1271.889, 1274.407, 1273.767, 1274.386. Spread 0.198%, median SM 1401.75 MHz, median board power 353.68 W, maximum temperature 66 C and maximum CPU 1.9473 cores. Gate temperatures 43, 48, 51, 54, 55, 55, 55 C. Throttle mask 0x4. Conformance 512, audit failures 0 of 7182. Source manifest 20/20 files matched. Yukon returned rejected. Reverted the change. The full run was 0.815 TOPS below d4c09c09. Comparable gate temperatures and lower clocks limit what can be inferred from this one comparison.

## hot34

I returned to 04e7c838 to isolate the effect of cache retention. The main and supplemental exchange buffers have 7.5 MiB of storage and the paired kernel processes a single weight layer per GPU partition. I tested giving the stores and the following multicast transfers higher L2 retention priority, aiming to reduce writeback traffic. A version for both pairs (keep8) compiled with a 40-byte stack in the L12 two-block kernel, so I reverted that part before timing. Hot34 restricts the policy to L3 producer stores and L4 consumer loads. It changes no indices or arithmetic. The two local host suites passed for both variants. On CUDA 13.4.92 the hot34 build used 168/156/163 registers in L34 and 159/156/160 in L12, measured in 1x2, 4x2 and 4x4 order. None of the six specializations allocated a stack frame. The candidate has no pre-submission GPU result.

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

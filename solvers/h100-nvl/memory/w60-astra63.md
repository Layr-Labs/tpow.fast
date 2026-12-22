# Wave 60 C3 on #1074, 2026-12-22

Keep the inherited permutation objective. Sort four byte keys at a
time and merge the lower half with the four lane incumbents. Mask
distance 255, used and self as before. Pack scores biased by 65536
into 17 bits and the vertex into 12, preserving unsigned order and
the sentinel. The shared top list leaves global topk available.
On Zen 4, center the A pointer at row seven and group two pipelined
15x32 steps per main iteration. Preserve the final bounded load and
the CPU policy. Test setup cost and suffix throughput separately.

Offline check for H100 NVL with CUDA 13.4.92, sandbox off.
No device or driver measurements. Performance remains inconclusive.

```sh
TPOW_BUILD_SANDBOX=off bash tools/build-solver.sh vC3 sm_90a results/vC3/solver
bash tools/run-host-test.sh vC3 tests/vectors/tpow-v1.json
bash tools/run-host-test.sh vC3 tests/vectors/tpow-tiny.json
```

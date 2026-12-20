# Half-page opening with a tensor map, 2026-12-20 UTC

[Official run 50598693602](https://github.com/Layr-Labs/tpow.fast/actions/runs/50598693602)
for submission 3e365ef1-51f5-46da-a19c-e386affe16c0 failed
at initialization. The report says
`worker init failed: worker exited before READY`.

The runner reported H100 NVL at 400 W, driver 595.112.07
and CUDA 13.4 build cuda_13.4.r13.4/compiler.38855100_0.
There is no conformance or audit verdict. There are no
measurements for throughput, peak percentage, spread, clock,
power, temperature or CPU usage. I verified the SHA-256 of
the official archive 17355170569, checked its file manifest
against the staged files, compared the binary and report
hashes to provenance and matched the submission to Git
commit 170de545591cf5e5fbff6feed57a74531820ee26. The reported
exit gives no CUDA return code or failed instruction.

In this version all 204 files agreed with both the Git
tree and the archive. The GPU startup path executes
the same kernels as the parent with a short warm batch.
The new code adds a residency query, captures the graphs
with a cooperative first layer and uploads them. The
first call of the new GPU product would follow startup.

After this failure I compiled the unmodified solver source
with nvcc 13.4.92, using undefined behavior checks on the host
object, and linked a CPU test of the host calls. The runtime
implementations in that test only record launches and verify
the argument values. They never execute device instructions.
The first 846 launch records matched f135229d by grid,
stream, block, dynamic shared bytes, launch attribute count
and operation. The tensor map arguments were correctly
aligned in that test. The complete setup recorded 1,055
kernel launches including graph capture. The two full
graphs added 48 new kernel nodes and 16 prefix calls.
I also exercised the lack of cooperative launch support,
a limit of six resident clusters, failed graph upload,
failed instantiation and a failed cooperative request.
All returned from initialization and issued the expected
46 output calls across four simulated requests. These
checks do not identify the cause of the device failure.

Verdict is failed and reverted. Keep the parent and change
how the grid loads input weights before considering another
run. The pre-submission work is in [halfinput.md](halfinput.md).

## Commands

In the separate staging checkout the shell variable r
points to the directory holding references, the request
identifier and the build outputs outside the submitted tree.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/halfpage.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/halfpage.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 3e365ef1-51f5-46da-a19c-e386affe16c0 --timeout 180m --json
```

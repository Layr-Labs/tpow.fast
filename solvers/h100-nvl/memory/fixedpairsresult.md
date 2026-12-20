# Two fixed weight senders per column, 2026-12-20 UTC

I tested the assignment in [the retained-line study](linehandoff.md).
The first two rows supply every weight on the even columns.
Rows two and three serve the odd columns. All 16 ranks send
their activation quarters. A retained request includes one
128-byte line of each half from the identical panel to order
the returns. The additional 1820672 source bytes per full
grid enable a fixed three or six remote releases per rank.
The 4 by 2 path also sends its weight request first. The
test preserves the activation layout, model permutation,
selector, projection, launch lengths and CPU policy of
f135229d. The question is whether simpler releases save
enough time to cover a less even split of the requests.

After 96 compiler probes I checked both complete builds on
12.8.93 and 13.4.92, including zero spills and zero stack
use. I replayed both slot lifetimes, retained byte contents,
descriptor pairs, projection staging, the selector, host
dispatch and the public vectors. The staged solver contained
206 regular files. All 34 kernels matched its development
binary at the native instruction level in CUDA 12.8.93.

## Official result

[Run 50602091239](https://github.com/Layr-Labs/tpow.fast/actions/runs/50602091239)
for submission df9fcf38-0f71-488e-a4cd-5e001738ed31 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17356133398 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fixedpairs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fixedpairs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait df9fcf38-0f71-488e-a4cd-5e001738ed31 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| df9fcf38 | 1254.882 | 75.1201 | 0.9058 | 1387.22 | 355.30 | 65 | 1.97513 |

The warm-ups took 7.119580062 and 7.149751365 seconds.
The five measured calls of 4,194,304 units took
7.17911631, 7.206301157, 7.219782926, 7.232775711, 7.244365254 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Revert. The fixed version finished 6.183 TOPS below the
rotating parent f135229d, with 0.9058% spread on this trial.
Reducing the remote release count by about ten percent and
trimming the repeated loop yielded no demonstrated speedup.
The allocation also increased weight traffic and unbalanced
the issuing blocks. One run cannot identify the effect of
each change or resolve a small difference within the spread.
Keep f135229d as the reference for this series.

# Holding weights across tile turns, 2026-12-20 UTC

This extends 6afb50d7 in three ways. In the 120 stationary
projection blocks, warp group two retains a private W5 slice
in registers and publishes it to a retired shared region
on each turn. The search for a weight order bids on
directed cycles for eleven rounds and links them in chains.
A larger, 128-row tile builds the distance table. The other
four weight layers share this search. Input order is unchanged.

On CUDA 13.4.92, the 2 by 8 projection loop compiles to 509
static instructions compared with 524 in 6afb50d7. The
worker uses all 168 available registers per thread with no
spills. The two-publisher version and partial retention were
discarded. Address replay covered 15,204,352 vectors and
an event simulation reached 10,993,664 nodes. Distance table
replay matched 67,108,864 entries. Scalar dense checks matched
512 public outputs, six prefixes and three additional cases.
See the staged note and the separate local experiments in
this directory for the schedule, alternatives and limitations.

## Official result

[Run 50570105697](https://github.com/Layr-Labs/tpow.fast/actions/runs/50570105697)
for submission 78c996c2-9195-4e97-9b0a-f25059ee5640 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17342752052 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/heldweights.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/heldweights.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 78c996c2-9195-4e97-9b0a-f25059ee5640 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 78c996c2 | 1256.753 | 75.2322 | 0.6080 | 1387.59 | 354.44 | 65 | 1.97539 |

The warm-ups took 7.122220277 and 7.157668786 seconds.
The five measured calls of 4,194,304 units took
7.183408579, 7.209033231, 7.227194434, 7.22674389, 7.208872629 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected this for speed. It is 0.140 TOPS slower
than 6afb50d7 and 2.409 below the 84da8b30 reference.
The difference from 6afb50d7 is small against the spread.
The gap to promotion is 106.945 ms at the median. The
first warm-up is within 0.02 ms of the 6afb50d7 warm-up.
Both first warm-ups miss the promotion target.
The comparison changes three features at once. It cannot
separate changes in cost per cycle from any clock gain.
Do not infer a power saving from the software transition
model. Test the input product separately from this line.

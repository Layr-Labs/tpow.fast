# Fifty-six writers and fifty-six readers, 2026-12-19 UTC

The new b138 schedule targeted L2 reuse on the first two
hidden products of 6ef586b7. All nine source files of that
parent were matched to its official tree. The main launch
splits 112 blocks evenly between the two products, with
two 2 by 8 groups on each side covering 512 rows of tiles
and a third plus half a physical cluster doing another
384 rows. These last groups take four steps to cover three
pairs of rows. The large group does left AB, left CD,
right CD, right EF. The small one does quarters 2 and 3
of AB, then quarters 0 and 1 of EF. Each consumer waits
for 16 column owners, then retires its last read before
asking for its next input. The first 512 rows rotate over
six slots and the last 384 over eight slots. Twenty other
blocks independently handle 160 rows in two ordered passes.

In the compiler study b130 had a 72 byte frame. The shorter
unroll in b131 got to 32. The direction split in b132 did
away with spills, but specializing all six cases in b133
cost 168 bytes. b134 and b137 with no prefetch compiled
without spills. b135 with two prefetched bias pairs and
b136 with one but longer unrolling had 8 byte frames on
13.4.92. Use b132 with the inactive branches removed in
b138. Both compilers gave 168 registers and no local or
stack bytes. The parent and new builds shared 22 identical
device functions out of 24. All 24 matched the staged
CUDA 12.8.93 build. The package covered 136 files.

The CPU simulator checked all 33,792 tiles, 499,712 stages
when counting the side pass once, 3,948,544 peer contacts
and 98,304 output vectors for one pair of tile rows. Its
4,096 event graph and 459,256 edges had no cycle. Using
the same physical repack and routing as b132, the CPU
arithmetic check matched all 512 public digests, including
a separate 11-case run under bounds and undefined behavior
sanitizers covering the largest valid index.

## Official result

[Run 50528044707](https://github.com/Layr-Labs/tpow.fast/actions/runs/50528044707)
for submission 1c7edbf3-b4d5-4471-ade6-3f5c03fdd8f7 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17325862066 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/bands.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/bands.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 1c7edbf3-b4d5-4471-ade6-3f5c03fdd8f7 --timeout 15m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 6ef586b7 | 1258.508 | 75.3372 | 0.6011 | 1386.85 | 354.27 | 65 | 1.94414 |
| 1c7edbf3 | 1214.092 | 72.6784 | 1.1290 | 1352.89 | 357.09 | 64 | 1.94630 |

The warm-ups took 7.362956892 and 7.401069463 seconds.
The five measured calls of 4,194,304 units took
7.417229516, 7.449918781, 7.462346781, 7.497025406, 7.501411917 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

**Revert.** Yukon rejected the result on throughput. The
clock fell 33.96 MHz while measured time went up. The median
of seconds times reported MHz per measured trial rose from
9,981 to 10,108 million cycles, an indirect estimate that includes
the sampling interval. A small working set did not ensure higher
throughput. The simultaneous weight streams may have competed
for the two L2 partitions. There were no profiler counters to
establish this or verify graph selection. Avoid repeating this
layout on the strength of the byte count.

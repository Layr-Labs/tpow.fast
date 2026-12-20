# Form the fixed activation address directly from each band, 2026-12-20 UTC

## Source and opportunity

I started from all twelve files in 66d5e713.
That run reached 1272.455 TOPS, with a median SM
clock of 1408.875 MHz. I kept its initial register
word, the independent release from thread 128
in 69e0378f, the ranges from 79f96615, the fixed
weight addresses from 8c9ed119 and the projection
layout from 114c2f42. The held word uses the earlier
scratch region from fd36bad4. Only layer_flow.cuh
changes here. The timing for 90f07d97 tested a
different physical order and c7025c62 tried moving
another four rows. They reached 1271.825 and
1271.283 respectively. This experiment retains the
original order and 2049 and 2016 visits per block.

A wide input spans 8448 tile rows. In the previous
version the issuer found a row, split it at a
4096-row boundary, converted the low part to a
strip index and a row inside a strip, then added
the high address to its base again. That general
formula also covers the two blocks that sweep
the columns. For the other 64 blocks of each
product the row inside a strip never changes.
The issuer can start there and compute the rest
of the address directly.

## Direct input address

One tile of a panel is 192 times 128 bytes.
Its four rows use 98304 bytes. Thirty-two panels
interleaved this way use 3145728 bytes per band.
The writer reads from source plus 24576 times
its line, then advances by exactly one band per
visit. Convert the visit to size_t before the
multiplication. At visit 2048, the displacement
is already 6 GiB. The reader starts with the same
line within the ring. It alternates between two
bands, using the low bit of its visit index.
The old 4096-row window is a whole number of
bands. These expressions therefore agree on both
sides of a window transition. Both paths add the
same panel displacement and preserve the original
source slice within the panel pair. The source
and multicast mask for weights are untouched.

The sweeping blocks retain the general row
formula, which also handles eight visits to one
row. The retained panel pair at a visit boundary
still uses the existing transfer predicate.
Bias, expected bytes, remote returns, group
waits and all launch parameters are unchanged.

## State in the issuing lane

The elected lane in warp zero is the only lane
that both awaits input and makes the activation
requests. The election executes once outside
the loops. It awaits the initial input before
step zero and checks the next one after issuing
step fifteen. If a handoff times out, the reader
uses a disjoint region starting at row 32 to
drain the cluster safely. The issuing lane can
hold a byte offset for that region. Initialize
it to zero and change it to 24 MiB on a missed
input. A later successful wait cannot reset it.
Because 32 is divisible by four, this address
is the same for every panel as adding 32 to
the tile row. The region was already cleared
and allocated during setup.

I left the shared state on every writer because
all three groups need its output address. I also
kept the original shared state for the 1 by 2
opening reader. Six drafts of a broader change
spilled in that kernel on CUDA 13.4. The closing
sweeping reader can hold its own offset. There
is no change to proxy fences, retry limits,
the independent row signal, or host replay.

## Compiled code

I built the full solver with CUDA 12.8 and 13.4.
Both have 41 device bodies. Comparing decoded
instructions to 66d5e713 leaves 36 identical in
each build. The seven paired kernels lose 24 load
sites and 12 stores of the shared word at 0x38828.
The two 4 by 4 kernels retain three load sites
each for writers. There are no spills. I checked
1280 register parities and 640 held accumulator
destinations. The paired bodies still have 320
static large matrix instructions in each build.

For CUDA 13.4, the opening 4 by 4 body shrinks
from 3200 to 3048 instructions and the closing
body from 3216 to 3120. Their two spans containing
32 large matrix operations shrink from 748 and
769 to 682 and 700 for the first pair and from
726 and 764 to 683 and 728 for the second pair.
These static spans include branches. Only an
official run can tell us how much of that work
was exposed on the critical path.

## Independent tests

I compared the extracted source against the full
band and row formula at 8650752 positions. These
include 8626056 positions with an actual input
request. The test also covered 4325376 reader
positions with recovery enabled. Of the writer
positions 1529120 were at or beyond 4 GiB,
including 131072 at or beyond 6 GiB. Eight faults
in the address calculations failed the test.

A separate check covered the election and call
guards. For all 132 reader roles I tried a clean
launch, every first missed row, subsequent apparent
successes and a second failure. The 263412 scenarios
checked 16846896 actual addresses at handoffs,
12635922 in the recovery region. All seven negative
controls failed. Both dependency graphs drained
103876608 nodes. Queue tests covered 32 normal and
1048 recovery schedules. The route replay checked
540672 tiles and 1073272 retained panel pairs.

An independent arithmetic replay included 17024
tiles, 53552873472 scalar hidden products, 13074432
quantized bytes, 104595456 projection products and
25536 outputs. It caught fifteen mutations. The
partial result tests checked 830472192 writes.
Both host objects passed 19 scheduling cases each.
The CPU replay matched 512 reference digests.

## Official result

[Run 50663506186](https://github.com/Layr-Labs/tpow.fast/actions/runs/50663506186)
for submission 16f93fe2-6afe-40e4-b8e6-43bafddb4bd0 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17381217788 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/bandaddress.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/bandaddress.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 16f93fe2-6afe-40e4-b8e6-43bafddb4bd0 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 16f93fe2 | 1270.406 | 76.0495 | 0.4115 | 1402.50 | 354.69 | 66 | 1.97443 |

The warm-ups took 7.096069982 and 7.12637543 seconds.
The five measured calls of 4,194,304 units took
7.141291721, 7.111987564, 7.117544213, 7.131556791, 7.1324748079999996 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1270.406 TOPS it was 2.049 TOPS below 66d5e713. The change in the sustained clock was also negative. The shorter spans in the compiled transfer path do not establish an improvement on the GPU. These measurements do not separate the change in address arithmetic from the local recovery offset. Retain the parent for the separate starting word test.

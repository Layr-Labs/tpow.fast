# Sixteen input channels per block, 2026-12-20 UTC

The hypothesis was to avoid the full-width intermediate
for 896 of the 1056 rows of tiles. The first 112 blocks
kept raw 64-byte inputs in the first 10.5 MiB of each
page. Within one row of eight blocks each block computed
16 channels per 128-wide input slab and published
those channels among the eight. Three rotating slots overlapped
the two kinds of product. The last 20 blocks used a
separate input product. The 16-block path was guarded
by cluster capability and occupancy. I used the integer
reset instructions from before 2703059b.

The CPU checks covered 16,896 tiles, 5,505,024 input
vectors, 35,324,736 phase events and 1,622,016 dispatch
cases. The independent computation reproduced all 512
outputs, six prefixes and three extra Rust cases.
After the first 124-byte spill, only two-way unrolling
survived the variant search. The final opening used
168 registers and 221,240 dynamic shared bytes. All 34
kernels used zero stack and local memory on both CUDA
12.8.93 and 13.4.92. The sandboxed build reproduced
the 34 kernels on 12.8.93. See [the multicast
study](inputmulticast.md) and [the final physical
order](inputphysical.md).

## Official result

[Run 50575004219](https://github.com/Layr-Labs/tpow.fast/actions/runs/50575004219)
for submission 6834b6a6-80ec-4a75-bb43-30c2385be064 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17345540222 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inlineproduct.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/inlineproduct.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 6834b6a6-80ec-4a75-bb43-30c2385be064 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 6834b6a6 | 1066.127 | 63.8208 | 0.5916 | 1487.14 | 360.60 | 66 | 1.97575 |

The warm-ups took 8.385698682 and 8.432702752 seconds.
The five measured calls of 4,194,304 units took
8.45970864, 8.50064144, 8.474864401, 8.498025894, 8.509823384 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected this worker for speed. It is 193.035 TOPS
below 84da8b30. Even the faster warm-up was slower than
every measured call of 2703059b. The median time is
1,395.937 ms over the promotion boundary. Median clock
multiplied by median time was 26.82 percent higher than
for 84da8b30 despite a 102 MHz clock advantage. This
coarse execution cost does not separate the timing of
the two kernels. Smaller matrix instructions, repeated
replication among eight peers and synchronous waits
remain possible contributors. Neither the host
replays nor the spill checks predicted the loss.
Discard this entry. Return to the separate input product
and test the full layer schedule independently.

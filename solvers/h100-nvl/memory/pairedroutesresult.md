# Change both peer sets to split the fresh transfers evenly across adjacent block pairs, 2026-12-21 UTC

## Change the routing while keeping both instructions and payload fixed

The 1302.441 TOPS worker 9e74cfee alternates
two sets of eight weight issuers across the
two pipeline slots. On each fresh step all
sixteen blocks of the main cluster also issue
a 12 KiB slice of an activation. Previously
adjacent ranks in the same column had the
same high row bit. Pairs could request either
24 or 88 KiB. I want a single 32 KiB weight
request in each adjacent pair plus both 12 KiB
requests on every fresh step. That gives 56 KiB
for each pair. The combined 448 KiB does not
change. Retained steps still request 24 KiB
per pair. These counts exclude the private bias.

The target is 18.362 ms, or about 0.264 percent
of the parent trial. Reducing a burst imbalance
could help a group that is waiting for its last
multicast input. A time benefit is uncertain.
The physical placement of cluster ranks and the
arbitration between active groups are unobserved.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |
| [23c5b96f](https://github.com/Layr-Labs/tpow.fast/actions/runs/50758647731) | 1296.506 | 6987.995 | 1404.12 | 368.89 | 0.3543 |
| [28d67730](https://github.com/Layr-Labs/tpow.fast/actions/runs/50816803803) | 1299.660 | 6971.038 | 1409.59 | 368.27 | 0.4330 |
| [7a6e9332](https://github.com/Layr-Labs/tpow.fast/actions/runs/50826641927) | 1298.786 | 6975.725 | 1407.77 | 368.61 | 0.0730 |

I matched the parent archive and source, and
the two identical controls that differed by
3.174 TOPS. I used the 15ad33b1 assignment as
the starting point. My 8d743fbe used fixed
weight suppliers with new row labels. On
23c5b96f the two ranks in a pair issued either
a weight or a complete activation panel.
28d67730 changed the slot choice. 7a6e9332
tested a split using a separate issuer function
with the same row and column groups as before.
I also compared the assignments in b57334a7.
Here I changed both peer sets and kept the
high row bit as the only selector. I retained
the complete release sequence even when a
panel is reused, following the earlier check
in 67a88a19.

## Screening the maps

Index physical ranks by p from 0 to 15.
A digit in a four-digit map is a hexadecimal
mask. Its value for p is the parity of p AND
the mask. Read the digits as low row, high
row, low column and high column in that order.
I enumerated 20160 ordered quadruples of
independent masks. I grouped those with the
same unordered row sets, unordered column
sets and same high row bit. This left 1680
patterns. I tested labels explicitly again
after choosing the actual four masks.

I used [Wang's Hopper DSM measurements](https://seanzw.github.io/posts/gpu_dsm_bw/)
to choose which arrangements to compare.
Those tests concern H200 and remote shared
memory. They do not measure TMA multicast
on the H100 NVL. For this screen I counted
requests between logical endpoints without
assuming a particular multicast tree.

* Require one weight source in every adjacent
  pair on each slot. Require four distinct
  rows in each aligned group of four and a
  difference of one in the two issuer counts
  among the three ranks of each parity for
  every six ranks starting on a pair boundary.
  There were 320 patterns.
* Over two fresh steps count every delivery
  outside the source once for its 12 or 32 KiB
  request. This totals 2688 KiB. Keep the 80
  patterns with at least 512 KiB between the
  two members of adjacent pairs. Keep the 27
  with at least 384 KiB between ranks two
  apart in either direction modulo sixteen.
* Insert an unused pair into a hypothetical
  row of nine pairs at each of its nine
  possible positions. Divide the resulting
  eighteen ranks into three consecutive
  groups of six. Within each group split
  ranks by parity. For each slot separately
  sum demand by source and destination group
  and parity. Rank by the largest bin across
  all eighteen cases. The next comparison
  uses the sum of those eighteen maxima.
  These numbers describe the screen only.

| Map | Pair KiB | Two apart KiB | Worst KiB | Sum KiB |
|---|---:|---:|---:|---:|
| 1e6a, parent | 512 | 448 | 112 | 1728 |
| 174a | 512 | 384 | 92 | 1512 |
| 2f4a | 512 | 0 | 88 | 1584 |
| 7a24 | 512 | 192 | 88 | 1404 |
| 1749 | 0 | 896 | 96 | 1536 |
| d36a | 512 | 256 | 96 | 1680 |

174a had the smallest worst bin among those
passing all filters. I also compiled 2f4a,
d324, 164a, 7a24, 1749, 1a68 and d36a. Some
trade away every two-apart transfer. Others
keep uneven issue loads. No GPU score is
implied by their position in this table.

## The selected assignment

The packed row and column words are 0xc66cc66c
and 0x5f0af5a0. The row masks are 4141, 2828,
1414 and 8282 in hexadecimal. The column masks
are 0c03, c030, 030c and 30c0. For every
logical column each row label appears once.
Every row has the four distinct column labels
needed to select all four activation slices.

The source masks are 0x6969 on slot zero
and 0x9696 on slot one when alternating. For
example rank zero has activation peers 0, 6,
8 and 14, and weight peers 0, 1, 10 and 11.
On slot zero ranks 0 and 11 supply the two
weight panels for that column. On slot one
ranks 10 and 1 supply them. The low row bit
still chooses the panel. On earlier compilers
the even set supplies both slots. Return votes
still follow the union of the activation set
and the active weight sources in that column.
A source gets seven votes when it supplies
weights and four otherwise. The 4 by 2 and
1 by 2 cases never use these maps.

## Verification

I extracted the tables and the actual release
expression for all eight compiled versions.
For each I checked both compiler policies,
both transfer orders, seven cluster bases and
32 consecutive visits. Each test checked 229376
receivers, 1320704 delivered fragments, 55552
retained panels and 1261568 return votes. On
174a the test also checked the byte total on
57344 pair steps. All eight faults were caught
on every version.

The one, eight and 32-grid ordering tests passed.
The largest opening included 429361152 events
and 734129392 dependencies. The closing had
415472640 events and 727808346 dependencies.
No cycle or mismatched count occurred. All
fifteen damaged graphs were detected. The
paired path also passed 202752 cases and five
negative controls. The admission checks covered
73101 cases. Two host calculations each matched
512 reference digests, eight standard digests,
six intermediate prefixes and three additional
Rust results. One used pooled permutations
computed on sixteen matrices.

In both full builds the other 55 bodies are
byte identical to the parent. I checked the
actual encoding of every difference. The upper
64 bits of every instruction match. The lower
64 bits change only in the 32-bit immediate
field. Every change corresponds to the new
packed maps, peer sets or issuer masks. On
CUDA 13.4.92 this affects 64 opening and
19 closing instructions. The two bodies retain
159 and 168 registers and 4400 and 3272 slots.
On CUDA 12.8.93 it affects 39 and 29. Both
builds have zero stack and local allocation,
all integer tensor operations retain saturation,
and all 1948 and 1820 checked register pairs
respectively use opposite parity.

## Official result

[Run 50861219474](https://github.com/Layr-Labs/tpow.fast/actions/runs/50861219474)
for submission c0f525ce-123e-46d7-8e0a-729ce1cc74c1 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17463148108 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedroutes.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/pairedroutes.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c0f525ce-123e-46d7-8e0a-729ce1cc74c1 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 8f1f10ea | 1300.619 | 77.8580 | 0.4341 | 1412.64 | 367.91 | 65 | 1.95524 |
| d7b93141 | 1300.786 | 77.8681 | 0.4313 | 1405.74 | 367.52 | 66 | 1.95585 |
| 97257fd1 | 1300.212 | 77.8337 | 0.1066 | 1410.61 | 367.76 | 66 | 1.95463 |
| 57e9cece | 1297.395 | 77.6650 | 0.1138 | 1403.92 | 368.91 | 66 | 1.95538 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 28d67730 | 1299.660 | 77.8006 | 0.4330 | 1409.59 | 368.27 | 66 | 1.95477 |
| 7a6e9332 | 1298.786 | 77.7484 | 0.0730 | 1407.77 | 368.61 | 66 | 1.95459 |
| c0f525ce | 1298.710 | 77.7438 | 0.3128 | 1405.34 | 368.62 | 66 | 1.95531 |

The warm-ups took 6.937088611 and 6.97113179 seconds.
The five measured calls of 4,194,304 units took
6.99123437, 6.96938779, 6.972790337, 6.976705909, 6.976134353 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6976.134 ms median took
19.983 ms longer than 9e74cfee. Its fastest
measured call reached 1299.967 TOPS,
2.474 TOPS below the parent's median.
The earlier experiment 7a6e9332 that
redistributed issuers had a median only
0.409 ms quicker, though its base and
its mapping both differ. The first
warm-up of this entry took 6937.089 ms.
That call was outside the measured set.
The five measured trials give no evidence
that the equal transfer totals paid off.
The physical placement of a logical peer
pair remains unobserved by the benchmark.
Keep the two original routing tables.

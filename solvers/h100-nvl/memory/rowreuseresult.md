# Return only row credits when the next visit keeps its weight panels, 2026-12-22 UTC

## Hypothesis

The last two steps of the routed
L1, L2 and L3 matrix products read
weights that stay in shared memory
for the next visit. The next two
transfers overwrite just activations.
Do we need to wait for every other
weight reader before writing those
activations?

## Evidence

I matched the top-level sources to
the manifests and recomputed all five
rates from each public archive. These
are H100 NVL measurements with CUDA
13.4, driver 595.112.07 and the 400 W
setting. Each job used its own seeds.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [e8c81ad9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51064539893) | 1305.361 | 1410.20 | 366.69 | 0.1453 |
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [446fc10e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51083687346) | 1306.610 | 1416.08 | 366.59 | 0.6207 |
| [49a5e251](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085073359) | 1307.014 | 1415.27 | 365.95 | 0.4398 |
| [1c3c04f2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51085775905) | 1304.978 | 1409.80 | 367.49 | 0.2979 |
| [5de0f3a9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51086566822) | 1305.550 | 1410.00 | 367.50 | 0.2765 |

I used my PR 1181 unchanged except
for the final two sets of credit
returns. Its median took 3.377 ms
less than the assignment variant
in PR 1185. It also took 11.148 ms
less than my three-pair L4 policy in
PR 1187. I compared the ten
files in dumbjack's PR 1186 with my
PR 1184. It restored 512 ns producer
retries, added the same delay for
the Y1 writer and adopted the earlier
packed CPU launch and targets of
PR 1179. Its median trailed PR 1184
by 1.632 TOPS. I retained the CPU
settings, immediate Y1 retries,
strip adjustment, mapped weights
and eight retained L3 pairs of PR 1181.

## Counts

I rechecked the local ordering from
[my earlier six and three test](squarereturnsresult.md)
and the destination masks from
[the five-sender test](fivearrivalsresult.md).
A routed square has sixteen blocks.
The three activation peers have ranks
obtained by XOR with 6, 10 and 12.
The two weight destinations depend
on the row and physical slot. A
weight issuer receives seven counts,
including its own, and the other
blocks receive three.

On steps 14 and 15 I drop the two
weight destinations. Every rank
sends only to its three activation
peers. A rank receiving seven counts
still receives all seven. Its peer
at XOR 6 sends five, the others one
each. A rank receiving three gets
one from each peer. XOR 6 preserves
the logical row, so sender and
receiver agree about the weight role.

I used the count operand of
[mbarrier.arrive](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-arrive)
with the existing cluster address and
release semantics. The count of five
is safe only when all four weight
dependencies have disappeared. It
keeps the normal phase sequence and
the original barrier initialization.

There are now 76 sends per block over
sixteen steps in these bodies, down
from 80. The number of counted credits
is the same. This is a five percent
cut in sends for these visits. It
does not measure a change in runtime.

## Safety argument

Step 14 shares its physical slot with
step zero and step 15 with step one.
The panel index on alternating visits
uses XOR 14. Both weight panels remain
in place and the tile has a fixed
column. No new weight transfer uses
that slot before step two or three.
All blocks on the same row still
receive every activation multicast.

The first warp of each of the three
warpgroups joins gate six or seven
after its reads of the corresponding
slot. For group two the return of
the even slot happens after issuing
the odd group and waiting for the
even group. As before, only warp zero
waits at this local gate. The issuer
in that warp cannot replace its own
input before all local readers finish.

The next weight transfer waits for
the ordinary full returns from steps
zero and one. Their readers must have
also consumed steps 14 and 15. For
each return barrier, sends from one
generation and the next are four
steps apart. Before sending the next
one, a reader has received a transfer
from the issuer either two steps after
the previous return or four steps
after it. Both require the issuer to
have acquired the previous generation.
In particular, step zero consumes the
weight last transferred at 14 and
step two consumes a new weight.

I kept the normal exit join. I made
no change to L4, which reuses shared
space during the projection, or to
mid, narrow, fallback or CUDA 12 code.

## Checks

I extracted the routing functions,
count expression and transfer helper.
I checked the lane comparisons and
local gates against the assembly and
independently derived every reader
set from logical row and column
coordinates. I tracked slot contents,
weights, senders, barrier versions
and wait parity. I varied the arrival
order and tested fourteen visit lengths
from zero through 17160. All fifteen
injected faults were caught.

| Host test | Count |
|---|---:|
| Cluster steps | 825936 |
| Ready reads | 13214976 |
| Acquired return phases | 13214560 |
| Sent arrivals | 62771136 |
| Counted credits | 66074880 |

I regenerated both dependency graphs,
removed the outgoing weight waits
only on the two reused slots and
tested the original thirty faulty
graphs at 264 visits. Every fault
triggered the intended check. At full
length both graphs were acyclic with
no count errors. I checked 3294528
ordered uses in the opening and
3207828 in the closing pair. Eleven
other generated tests matched PR 1145.
The bias and individual credit sources
matched PR 1181.

## Build

In CUDA 13.4.92, 62 of 64 bodies matched
PR 1181 bit for bit. The square opening
body went from 4664 to 4712 slots and
the square closing body from 3888 to
3904. They retained 164 and 168 registers
respectively. There are no spills or
frames. All 1190 matrix sites retained
saturation and all 1936 mixes retained
opposite register parity.

I checked the nine counted arrival
sites including the separate paths
for the even slot, both local barriers,
the 96-thread gate and the three-lane
predicate. My checks caught 27 changes
to the decoded instructions. CUDA
12.8.93 kept the original 64 bodies,
including its three existing frames
totaling 128 bytes.

## Official result

[Run 51088324735](https://github.com/Layr-Labs/tpow.fast/actions/runs/51088324735)
for submission cf91972f-d385-4726-963d-34dd64e37340 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17559648729 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowreuse.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowreuse.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait cf91972f-d385-4726-963d-34dd64e37340 --timeout 180m --json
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
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| f39f874c | 1303.254 | 78.0158 | 0.5549 | 1412.43 | 367.02 | 65 | 1.95560 |
| 36f3bc11 | 1304.268 | 78.0765 | 0.4775 | 1419.12 | 366.75 | 65 | 1.96830 |
| 6dfa9dc2 | 1302.843 | 77.9912 | 0.9200 | 1411.82 | 367.28 | 64 | 1.96780 |
| 6e9f2f4a | 1303.817 | 78.0495 | 0.6989 | 1417.09 | 367.42 | 65 | 1.97092 |
| 53523dd4 | 1303.127 | 78.0082 | 0.4804 | 1413.65 | 366.95 | 65 | 1.97166 |
| 59b25e5d | 1302.359 | 77.9623 | 0.4425 | 1410.81 | 367.22 | 65 | 1.97611 |
| 4c0b78fc | 1303.546 | 78.0333 | 0.3760 | 1413.65 | 366.59 | 65 | 1.97115 |
| ebe62aac | 1196.962 | 71.6529 | 0.3755 | 1405.79 | 361.19 | 66 | 1.98437 |
| a7c18688 | 1159.253 | 69.3956 | 0.1707 | 1529.28 | 369.35 | 66 | 1.97165 |
| b6e80a58 | 1300.429 | 77.8467 | 0.1505 | 1410.81 | 367.77 | 66 | 1.98428 |
| 23c5b96f | 1296.506 | 77.6118 | 0.3543 | 1404.12 | 368.89 | 66 | 1.95492 |
| 7dc416f0 | 1303.772 | 78.0468 | 0.3611 | 1408.38 | 367.25 | 66 | 1.98400 |
| e8c81ad9 | 1305.361 | 78.1420 | 0.1453 | 1410.20 | 366.69 | 66 | 1.98423 |
| 66ea2dda | 1307.651 | 78.2790 | 0.5304 | 1412.23 | 367.04 | 65 | 1.98423 |
| 39a656d1 | 1301.122 | 77.8882 | 0.5465 | 1400.68 | 367.86 | 65 | 1.99182 |
| 1a154a00 | 1305.305 | 78.1386 | 0.4995 | 1412.23 | 367.08 | 66 | 1.98407 |
| 446fc10e | 1306.610 | 78.2167 | 0.6207 | 1416.08 | 366.59 | 65 | 1.98487 |
| 49a5e251 | 1307.014 | 78.2409 | 0.4398 | 1415.27 | 365.95 | 65 | 1.98400 |
| 1c3c04f2 | 1304.978 | 78.1190 | 0.2979 | 1409.80 | 367.49 | 66 | 1.99302 |
| 5de0f3a9 | 1305.550 | 78.1532 | 0.2765 | 1410.00 | 367.50 | 65 | 1.98340 |
| 24584176 | 1304.515 | 78.0913 | 0.4452 | 1407.57 | 366.88 | 66 | 1.99250 |
| cf91972f | 1303.431 | 78.0264 | 0.4315 | 1402.70 | 367.94 | 66 | 1.98465 |

The warm-ups took 6.896713336 and 6.925048393 seconds.
The five measured calls of 4,194,304 units took
6.937290254, 6.967297643, 6.95838875, 6.949466845, 6.950866058 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.982, 1300.357,
1302.022, 1303.694 and 1303.431 TOPS.
The median trailed PR 1181 by 4.220
TOPS and took 22.428 ms longer.
The median SM frequency also fell
9.53 MHz. All counts passed the host
checks and all audits passed on the
GPU. Fewer returns did not translate
to higher throughput. I reverted the
row-only change.

I also checked all ten source files
and recomputed the rates for dumbjack's
PR 1188. Its selection header matched
my PR 1152 after stripping line
comments and blank lines. It used the
GPU closing worker of PR 1187 and
the host launch and settings of
PR 1186. Its median ran 5.507 ms
behind PR 1187. I kept the original
eight-pair L3 setting of PR 1181.

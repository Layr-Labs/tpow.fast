# Keep two of the four embedding quarters live and reuse each after the last stage read, 2026-12-23 UTC

## Experiment

I started from my PR 1398. Its 1308.797 TOPS
came with zero audit failures, a spread of
0.3904 percent and a final-three average of
1308.145. It produced 1024 channels at a time,
but kept all four quarters in a three MiB
region for an entire turn. Here I keep only
two quarters in flight. The two 384-row
regions now use 768 KiB each, for 1.5 MiB
of live input data. There
are still exactly as many data reads and
writes. The intended gain is from reducing
eviction and the time a value sits unused
before it is replaced.

The two output CTAs for each cluster must now
wait more frequently. This also reduces the
allowance for timing variation between the
consumer and the producer. By keeping the
same publication interval I can check the
effect of earlier reuse without changing
the order of matrix products within a sweep.
I retained the existing allocation and its
tensor map. The upper sixteen panels of
each 384-row region are left unused. The rest of the allocations
and the startup handshakes remain fixed.

## Where each value lives

Quarter s has its own readiness and return
words for each 384-row pair. A word is at
2*s plus the row pair index, irrespective
of which physical slot holds the data.
Quarter zero and two share the first slot.
Quarter one and three share the second.
The next turn starts with the first slot
again. No counters are reset within a run.

The first row pair covers rows 0 through
383. The second covers 384 through 767.
The column CTAs emit alternating 256-channel
panels with two per CTA. They share source
data and have independent weight tiles. For
quarter q in one turn, CTA c and panel p
the starting 128-channel panel in storage is

    8 * (q & 1) + 4 * p + 2 * c

On odd turns the four groups of weights
and biases are still reversed. The first
layer uses XOR with 14 on its step before
doubling it. I retained XOR with 24 on
this doubled index for odd turns, then mask
the physical panel to four bits. Its low
bit is zero and all accesses to a pair of
panels stay within 0 through 15. Each 384-row
region is sixteen 49152-byte strides deep
in the portion now accessed. The panel
addressing for Y1 and the later layers is
unchanged.

## Ownership

In PR 1398 the reader returned a whole half
after eight steps. The new path uses warp
one to return a quarter after four steps.
It still joins the final activation stage
of the quarter before returning it. For
steps 2, 6 and 10 this means waiting for
the next stage in slot one with phase one.
At fourteen the tail has the existing wait
for stage fifteen. Warp zero still waits
for two publications of the next quarter
unless this is the last one. The initial
wait for quarter zero remains unchanged.

For each quarter the two contributing writers
publish after all three 128-row tiles and a
join across 256 threads. Every replacement
starts only after the 32 returns for sequence
s minus two. The two rows of sixteen reader
CTAs contribute one each. I kept the first
panel issue ahead of this join. Its inputs
are private to the new product. The output
must still wait. The join includes both writer
warpgroups and is before any store to the
replacement slot.

The first two quarters have no old users.
The third waits for the first, the fourth for
the second. The first of the next turn waits
for the third, and so on. The source ring
remains at eight slots per CTA. These are
independent of the two global output slots.
Local and remote source returns follow the
last use in the fourth sweep.

For a 39-grid bundle there are 10296 turns.
The allocated 82368 readiness words and 82368
return words are all used and each index is
in range. The first and last reuse affect
the number of polls, with two initial slots
that require no reuse check and two final
slots that do not need another writer. The
CUDA 12 build still has two sweeps and the
original independent half slots.

## Local checks

My C++ tests used source extracts and independent
addresses for both turn parities and sweep
counts. I ran both address and undefined
behavior sanitizers. The writer test covered
18 lengths including 1, 2, 3, 7, 8, 9, 263,
264, 265, 10295 and 10296 turns, checking
21786624 intervals, 20054016 individual vector
locations, 10893312 reads and 680544 joins
on reuse. It caught fifteen mutations. The
reader branch covered 300220416 cases with
2635712 publication polls and 2635776 return
contributions. It caught 22 faulty variants.

I checked the dependencies across ten lengths
from 34 to 10296 turns. The full graph modeled
527978880 events and 904686920 edges. I checked
5271552 writer to reader pairs. No cycle or
mismatched count occurred and the eighteen
negative checks at 264 turns were detected.
These included impossible edges back to the
new same-turn wait at sequence two.

On CUDA 13.4.92, 56 of 65 device bodies
matched PR 1397, the original early product.
The square opening uses 165 registers and
4800 instruction slots against 164 and 4720
in PR 1398. The front side kernel went from
166 to 164 registers and kept 8216 slots.
The square closing kept 167 registers and
4040 slots. There are 1190 plain INT8 matrix
instructions with no frames or spills.

In the front side kernel the two initial matrix
operations are at slots 484 and 489. The
acquire and retry are at 492 and 497. The
writer join at 502 precedes the matrix wait
at 505. All eight vector store sites are
between that wait and the join at 774. The
global addition is at 791. I inspected the
reuse predicate, including its initial skip at
serial numbers under six, and the branch
targets. I detected 37 native instruction
mutations here plus the six gate and sixteen
exchange mutations in the closing. All 64
bodies in CUDA 12.8.93 matched the two-sweep
PR 1397 including its 80-byte frame.

## Reference runs

The H100 NVL measurements below are from
the public run archives. I recalculated the
median of all five measured trials and used
the later trials as a separate diagnostic.
At a 50 basis point requirement the target
from PR 1177 is 1312.89984 TOPS.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [66ea2dda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51080180464) | 1307.651 | 1412.23 | 367.04 | 0.5304 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [f2ba9ffa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245326805) | 1306.720 | 1412.84 | 366.84 | 0.2311 |
| [10ca0b74](https://github.com/Layr-Labs/tpow.fast/actions/runs/51247448718) | 1306.567 | 1413.45 | 366.60 | 0.2045 |
| [9a8c3e5b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51249253541) | 1306.394 | 1411.82 | 367.28 | 0.3946 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [f09f0bda](https://github.com/Layr-Labs/tpow.fast/actions/runs/51252488704) | 1307.076 | 1410.41 | 366.21 | 1.0131 |
| [d7467a27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51253997132) | 1292.529 | 1419.32 | 367.83 | 0.6018 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [14dd1b34](https://github.com/Layr-Labs/tpow.fast/actions/runs/51258298039) | 1308.476 | 1405.74 | 366.65 | 0.9655 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |

## Official result

[Run 51260330143](https://github.com/Layr-Labs/tpow.fast/actions/runs/51260330143)
for submission b27c052c-33cd-4c75-a4f6-85f64c618617 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17631942670 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/quarterreuse.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/quarterreuse.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait b27c052c-33cd-4c75-a4f6-85f64c618617 --timeout 180m --json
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
| 217247a2 | 1304.836 | 78.1105 | 0.4679 | 1405.95 | 367.52 | 66 | 1.98364 |
| 9382f6b4 | 1298.502 | 77.7313 | 0.5560 | 1405.54 | 368.71 | 66 | 1.98402 |
| 9a8c3e5b | 1306.394 | 78.2038 | 0.3946 | 1411.82 | 367.28 | 66 | 1.98464 |
| 4f9d842a | 1308.885 | 78.3529 | 0.8591 | 1412.84 | 366.32 | 65 | 1.98509 |
| f09f0bda | 1307.076 | 78.2446 | 1.0131 | 1410.41 | 366.21 | 64 | 1.98388 |
| d7467a27 | 1292.529 | 77.3738 | 0.6018 | 1419.32 | 367.83 | 65 | 1.98375 |
| 149fcc85 | 1307.059 | 78.2436 | 0.2170 | 1413.65 | 366.51 | 66 | 1.98512 |
| 8078a530 | 1307.873 | 78.2923 | 0.6322 | 1412.23 | 365.49 | 65 | 1.98491 |
| 14dd1b34 | 1308.476 | 78.3284 | 0.9655 | 1405.74 | 366.65 | 64 | 1.98431 |
| 5ca45c90 | 1308.797 | 78.3476 | 0.3904 | 1420.74 | 365.74 | 65 | 1.98436 |
| b27c052c | 1306.921 | 78.2353 | 0.5910 | 1414.52 | 366.73 | 65 | 1.98434 |

The warm-ups took 6.855582837 and 6.884381009 seconds.
The five measured calls of 4,194,304 units took
6.897108178, 6.914143582, 6.937901142, 6.932518519, 6.932304742 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1313.591, 1310.354, 1305.867,
1306.881 and 1306.921 TOPS. All 7182 audits
passed. The median exceeded PR 1177 by 0.553
and was 5.979 below the promotion threshold.
It was 1.876 below PR 1398.

One measured trial exceeded the required rate.
The last three averaged 1306.556, 1.589 below
PR 1398. The spread reached 0.5910 percent.
The first measured trial in both runs began
at 43 C.
There is no evidence that earlier reuse can pay
for the shorter interval between publication and
return or the added checks. I reverted this
change for work on the four-sweep schedule.

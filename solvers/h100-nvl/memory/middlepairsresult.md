# Retain more bias pairs across visits on the two middle workers, 2026-12-23 UTC

## Evidence

My control is PR 1410. Its median of 1310.109
TOPS is 2.791 below the required rate. The
shorter spacing of PR 1417 opened at 1316.146
and finished at 1303.959, a wider range than
the control. I restored the 128 MiB spacing
and retained the two half returns. I also
kept all four producers after comparing PRs
1410, 1413, 1414 and 1416.

PR 1177 retained early bias pairs across visits.
My PR 1376 delayed the lane index to fit the
longer bias vector alongside the projection
ring. PR 1379 tried to keep more pairs in the
opening square but its median fell by 0.323.
The middle workers have a different instruction
schedule, with one active four-by-two cluster
in each phase. PR 1410 used just 159 registers
in its opening and 155 in its closing. I tested
whether the remaining capacity could reduce
the shared loads on each later visit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [acf5446e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51242162912) | 1306.177 | 1409.80 | 366.99 | 0.1797 |
| [7055ff16](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243041648) | 1307.361 | 1414.66 | 366.31 | 0.4958 |
| [4f9d842a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51250394301) | 1308.885 | 1412.84 | 366.32 | 0.8591 |
| [149fcc85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51254543925) | 1307.059 | 1413.65 | 366.51 | 0.2170 |
| [8078a530](https://github.com/Layr-Labs/tpow.fast/actions/runs/51255719399) | 1307.873 | 1412.23 | 365.49 | 0.6322 |
| [5ca45c90](https://github.com/Layr-Labs/tpow.fast/actions/runs/51259214832) | 1308.797 | 1420.74 | 365.74 | 0.3904 |
| [494f3512](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262219007) | 1305.693 | 1404.45 | 365.85 | 0.6964 |
| [d9db827a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51262966679) | 1308.063 | 1415.68 | 365.66 | 0.2487 |
| [c795a479](https://github.com/Layr-Labs/tpow.fast/actions/runs/51265250297) | 1308.439 | 1413.45 | 365.97 | 0.4904 |
| [c57040ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51266619290) | 1309.406 | 1416.28 | 365.57 | 0.5222 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [649bbf08](https://github.com/Layr-Labs/tpow.fast/actions/runs/51271957622) | 1307.373 | 1416.49 | 365.57 | 0.5316 |
| [ed6c6e5f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51273022234) | 1307.880 | 1413.45 | 366.18 | 0.6199 |
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [25ecc36c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51275239749) | 1306.600 | 1411.22 | 366.93 | 0.5936 |
| [9f6a77b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51277525573) | 1307.399 | 1408.58 | 366.23 | 1.2995 |
| [15980075](https://github.com/Layr-Labs/tpow.fast/actions/runs/51278705175) | 1309.254 | 1414.86 | 365.98 | 0.5364 |
| [34dc9203](https://github.com/Layr-Labs/tpow.fast/actions/runs/51279598165) | 1257.651 | 1451.44 | 353.60 | 0.5582 |
| [59ce2bed](https://github.com/Layr-Labs/tpow.fast/actions/runs/51280204769) | 1306.880 | 1412.84 | 366.39 | 0.1538 |
| [e5e7421e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51281271241) | 1309.034 | 1411.82 | 366.37 | 0.4286 |
| [60ad55e1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51283860712) | 1309.693 | 1414.05 | 362.03 | 0.9306 |

## What changed

On CUDA 13 the opening four-by-two worker now
uses thirteen pairs instead of eight. Each pair
holds two words. I also enabled the existing
late thread calculation in that epilogue to
limit the lifetimes that overlap the product.
The corresponding layer three worker uses
twelve pairs instead of six. Other shapes and
the layer four count stay unchanged.

The selected bias bank in these two workers is
fixed across visits. The shared input is still
filled on the first visit and loaded by lane
group at the last product before draining it.
Every subsequent visit can bypass five more
64-bit shared loads per thread in the opening
and six more in the closing. The checks of
the validity bit, the supplemental alternating
bank and the full weight and activation orders
remain unchanged. Any added cost from register
pressure may outweigh the load reduction.
The two workers account for only eight blocks
in each phase.

## Checks

I restored the counts and the thread flag in
a copy of the source and matched PR 1410. I
compared the actual transfer schedule and the
selected banks with independent expectations
over full and partial walks. An address and
undefined behavior sanitizer run checked
30778048 visits, 1348032 transfers and
1969795072 individual 32-bit words. The model
counted 75637408 early pair loads and 90965504
reuses. It caught 22 changes, including damage
to the new highest retained pair on later
visits in each changed worker. I checked the
same cases for counts of twelve and eleven,
and fourteen and thirteen.

63 of 65 device bodies in CUDA 13.4.92 matched
PR 1410 exactly. The opening middle worker
remains at 1768 instruction slots and now uses
168 registers. The closing middle remains at
2224 slots with 166 registers. The larger
alternative grew the opening to 1784 slots.
The smaller one used 166 and 163 registers.
The selected build has 1190 plain matrix
instructions, no frame and no register spills.

For each choice I inspected both native bodies.
The branch skips the early shared loads after
the first visit. Those loads cover distinct register
pairs and consecutive 32-byte displacements.
Each thread's remaining loads cover the rest
of the 32 pair positions after the drain.
I checked the register numbers, offsets, skip
targets, product counts, transfers and barrier
counts. The tests detected 156 native changes
per choice. The separate checks of the last
packets, ring exchange, release and input
producer detected 35, 16, six and 66 changes
respectively. All 64 CUDA 12.8.93 bodies match
PR 1410, including its 80 byte opening frame.

## Official result

[Run 51285195497](https://github.com/Layr-Labs/tpow.fast/actions/runs/51285195497)
for submission 3578f041-2ca1-40fa-a112-3a98020bcf46 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17642006976 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlepairs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/middlepairs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 3578f041-2ca1-40fa-a112-3a98020bcf46 --timeout 180m --json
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
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 649bbf08 | 1307.373 | 78.2624 | 0.5316 | 1416.49 | 365.57 | 65 | 1.98372 |
| ed6c6e5f | 1307.880 | 78.2927 | 0.6199 | 1413.45 | 366.18 | 65 | 1.98386 |
| b3054aa3 | 1310.109 | 78.4261 | 0.6338 | 1414.11 | 366.21 | 65 | 1.98408 |
| 25ecc36c | 1306.600 | 78.2161 | 0.5936 | 1411.22 | 366.93 | 65 | 1.98429 |
| 9f6a77b4 | 1307.399 | 78.2639 | 1.2995 | 1408.58 | 366.23 | 65 | 1.98463 |
| 15980075 | 1309.254 | 78.3750 | 0.5364 | 1414.86 | 365.98 | 65 | 1.98488 |
| 59ce2bed | 1306.880 | 78.2329 | 0.1538 | 1412.84 | 366.39 | 66 | 1.98427 |
| e5e7421e | 1309.034 | 78.3618 | 0.4286 | 1411.82 | 366.37 | 66 | 1.98445 |
| 60ad55e1 | 1309.693 | 78.4013 | 0.9306 | 1414.05 | 362.03 | 64 | 1.98473 |
| 3578f041 | 1306.575 | 78.2146 | 0.8558 | 1406.15 | 366.70 | 65 | 1.98411 |

The warm-ups took 6.850037678 and 6.87052379 seconds.
The five measured calls of 4,194,304 units took
6.891118933, 6.920330164, 6.934139776, 6.950229482, 6.942641533 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1314.732, 1309.183, 1306.575,
1303.551 and 1304.975 TOPS. All 7182 audits
passed. The median was 0.207 TOPS above the
promoted score, 6.325 below the required rate
and 3.534 below PR 1410.

The first two trials averaged 1311.957 but
the last three averaged 1305.034. The sampled
clock of 1406.15 MHz was also below PR 1410.
The binary reduction in repeated bias loads
did not produce a measured gain. I reverted
both middle workers to the counts of PR 1410.

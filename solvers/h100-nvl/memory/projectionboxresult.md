# Send the 8 KiB projection weight slice as four contiguous tensor rows, 2026-12-23 UTC

## Reason for this comparison

I returned to my 65-grid solver from PR 1376. In the 66-grid
version (PR 1381), the event after the last full closing
phase restored peak CPU use but gave up 3.952 TOPS on
the median. This test leaves batch scheduling alone.
It changes how the third group of the closing kernel
presents an 8192-byte transfer to the copy engine.

The regular column is already known when projection
starts. The older address path read the block index
again, recovered a cluster role, and added a multiple of
8192 to a global address. PR 1305 by toufic0710 showed
how to reuse the four column bits in the block metadata
and the existing warp election. I tried that on the
two-dimensional closing weights in PR 1350 with the old
linear request for the projection. PR 1350 was close
to its control. Here I combine the metadata path with
a dedicated two-dimensional tensor map for this smaller
request, on the four-slot version with the exchange.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [789468ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51096258247) | 1306.560 | 1411.22 | 366.79 | 0.2989 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [c8b24e7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51191891441) | 1306.921 | 1409.39 | 367.03 | 0.2355 |
| [1958a044](https://github.com/Layr-Labs/tpow.fast/actions/runs/51223279838) | 1306.358 | 1409.59 | 366.71 | 0.2662 |
| [defb9f75](https://github.com/Layr-Labs/tpow.fast/actions/runs/51224665655) | 1306.254 | 1410.00 | 366.69 | 0.6095 |
| [895c6bf0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51233865084) | 1306.859 | 1411.62 | 367.03 | 0.2538 |
| [68bd6d2a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51240510908) | 1306.500 | 1410.00 | 367.05 | 0.4068 |
| [5a93eb03](https://github.com/Layr-Labs/tpow.fast/actions/runs/51243675999) | 1302.548 | 1405.14 | 367.53 | 0.5260 |

These are earlier official results. The difference between
PR 1348 and PR 1350 is below the variation seen on repeated
identical sources. I used the instruction counts to choose
which variant to send for measurement.

## Transfer dimensions and selection

The packed projection weights still occupy 131072 bytes.
The new view uses unsigned 64-bit elements and 256 elements
per row. Its 64 rows have a byte stride of 2048. One box
is the full width and four rows high. The two element
strides are one. There is no map interleave or additional
swizzle. The storage already has the order used by the
register-by-shared matrix instructions. Repacking or
requesting a hardware swizzle here would change the
meaning of the bytes.

For column c the box starts at row 4c. The byte address
of element x and byte b in row j of that box is

    (4c + j) * 2048 + 8x + b

where c is in [0,16), j in [0,4), x in [0,256) and b in
[0,8). This enumerates the original contiguous slice at
8192c through 8192c + 8191. The last byte for column 15
is 131071. The map goes through the three existing closing
launches as a grid constant. Its encoding is checked with
the other maps at initialization. A failed encoding
therefore cannot start the optimized pipe.

For a routed block the upper four bits of the metadata
are four times the cluster's logical column group plus the
column in the four-by-four route. This equals the original
expression using the low two bits of the group index.
I keep the opaque register constraint and elected lane
from the PR 1305 approach only on that CUDA 13 route.
On the side path the two supplemental lanes still
traverse the same eight pairs forward and backward.
The first thread of group two initiates that request.

## Order through the last step

The third group has waited down to one outstanding
matrix group when its four warps join on barrier three.
On the square path it signals barrier ten to the first
group immediately. The weight transfer uses the high
input that has just been consumed. The shared destination
starts at 188416 and ends at 196608, exclusive. It leaves
the retained weight panels intact. One elected thread in
warp eight supplies the 8192-byte expectation and sends
the box, retaining the high-priority L2 hint. Both the
address and thread choice are uniform over their required
scopes.

The existing phase test remains ahead of all eight
projection products. There is no additional arrival,
shared scratch space or synchronization between the
group issuing the transfer and the group handling the
new input. The output reduction, four-slot reuse,
exchange and final count passed to both digest paths
are the original ones. The old linear transfer remains
available with the CUDA 12 build.

## Local checks

I extracted the two tensor dimensions, column expressions,
packing body, route functions and destination into a
host test compiled with address and undefined behavior
sanitizers. It checked the identity permutation and 31
shuffles, all 131072 packed byte positions for each, and
the mapping back to their original weight values. I
compared the row view and the original linear view on
4194304 bytes in 512 transfers. The route checks covered
402504 selections, including both swap directions,
all square block ranks under the possible logical group
indices, and the supplemental role on each side block
through 16736 visits. Fourteen deliberate indexing,
packing or stride faults were rejected. These checks
exercise addresses and values on the host. They cannot
establish timing or GPU concurrency.

I compared three CUDA 13.4.92 builds. Using a fixed issuer
and the direct metadata expression gave 3784 instruction
slots on the square closing. Keeping the metadata
constraint with a fixed issuer gave 3792. The selected
elected version gave 3784, with one election instruction
in the kernel instead of two. It has 90 R2UR instructions
against 93 on PR 1376. The square closing uses 168
registers. The side closing stays at 160 and 5160 slots.

After matching the added argument on the closing kernels,
62 of 64 CUDA 13 bodies match PR 1376 byte for byte.
Each of the two changed bodies replaces one plain bulk
copy with a two-dimensional load. I checked the order
from the last group join through the transaction and
phase check to the first projection instruction. I also
checked the exchange and early bias loads. These checks
rejected 10 handoff faults and 17 changes around the
exchange and conversion. The full binary has 1190 plain
integer matrix operations and zero frame bytes. The
staged CUDA 12.8 build keeps 80 aggregate frame bytes.

## Official result

[Run 51245838968](https://github.com/Layr-Labs/tpow.fast/actions/runs/51245838968)
for submission 4bea144c-1f92-4472-986f-49aadfb857b9 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17626272400 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/projectionbox.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/projectionbox.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 4bea144c-1f92-4472-986f-49aadfb857b9 --timeout 180m --json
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
| 0d6bd38c | 1304.265 | 78.0763 | 0.6145 | 1402.70 | 367.62 | 65 | 1.98375 |
| 68bd6d2a | 1306.500 | 78.2101 | 0.4068 | 1410.00 | 367.05 | 66 | 1.98328 |
| ca621203 | 1306.658 | 78.2195 | 0.1940 | 1410.20 | 366.74 | 66 | 1.98389 |
| ef3047f0 | 1304.988 | 78.1196 | 0.4870 | 1405.54 | 367.38 | 66 | 1.98454 |
| acf5446e | 1306.177 | 78.1908 | 0.1797 | 1409.80 | 366.99 | 66 | 1.98320 |
| 7055ff16 | 1307.361 | 78.2617 | 0.4958 | 1414.66 | 366.31 | 65 | 1.98439 |
| 5a93eb03 | 1302.548 | 77.9735 | 0.5260 | 1405.14 | 367.53 | 66 | 1.98310 |
| 2888ee04 | 1305.452 | 78.1474 | 0.4479 | 1405.95 | 367.32 | 66 | 1.98437 |
| 4bcca277 | 1301.536 | 77.9130 | 0.2207 | 1411.22 | 367.76 | 66 | 1.98322 |
| f2ba9ffa | 1306.720 | 78.2233 | 0.2311 | 1412.84 | 366.84 | 66 | 1.98466 |
| 4bea144c | 1304.505 | 78.0907 | 0.2463 | 1412.84 | 367.40 | 66 | 1.98322 |

The warm-ups took 6.900047238 and 6.923620875 seconds.
The five measured calls of 4,194,304 units took
6.958142616, 6.945145312, 6.941018206, 6.945184301, 6.944948719 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1302.068, 1304.505,
1305.281, 1304.498 and 1304.542 TOPS.
Yukon reported no failed audits in
7182. The median was 1.995 below
PR 1376 and 8.395 below promotion.

The last three rates averaged 1304.773
against 1307.124 for PR 1376 and
1304.779 for PR 1350. The tensor
view saved eight slots in the
square binary, but no timed trial
reached the control median. I
restored the single linear request.

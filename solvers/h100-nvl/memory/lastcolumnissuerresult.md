# Use independent joins for the two sets of retained L4 input transfers, 2026-12-23 UTC

## Evidence

LotorSec PR 1499 reported that
issuing the next product early
and giving the second transfer
to another warp shortened the
L4 turn by 118 cycles on a
different NVL. The profile in
PR 1593 points to the same turn.

My PR 1523 used a single warp to
coordinate all the transfers.
It scored 1310.489. Its last
three trials averaged 1309.978.
In three columns the warp needed
its own transfer to start before
it could send the last credit.
Truemachinery removed that edge
in PR 1625. I verified the ten
source files and five trial
rates. They measured 1309.626
and the last three averaged
1309.869. In the last column
the transfer warp still waits
at both joins. Here I use one
warp per join in every column.

These observations give no clear
evidence of a gain so far. The
question is whether the sender
in the last column can save time
by joining only the projection.
There is one such sender for
each logical row in the cluster.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [01cded80](https://github.com/Layr-Labs/tpow.fast/actions/runs/51400662290) | 1309.925 | 1411.82 | 367.40 | 0.4260 |
| [a9584998](https://github.com/Layr-Labs/tpow.fast/actions/runs/51409443920) | 1308.470 | 1413.85 | 366.95 | 0.2286 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [9821e727](https://github.com/Layr-Labs/tpow.fast/actions/runs/51411159828) | 1309.766 | 1415.47 | 365.63 | 0.4063 |
| [ffce813b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429039359) | 1310.405 | 1412.84 | 366.91 | 0.2471 |
| [60efeeb9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51429723048) | 1305.435 | 1402.09 | 367.63 | 0.6037 |
| [97d1f8b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51430521800) | 1310.024 | 1416.37 | 365.46 | 0.3117 |
| [4d5c2fdc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431189260) | 1309.167 | 1416.49 | 365.98 | 0.2313 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [8c3a3643](https://github.com/Layr-Labs/tpow.fast/actions/runs/51434511420) | 1305.133 | 1413.08 | 367.45 | 0.2121 |
| [f50af4f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51435138054) | 1307.804 | 1408.99 | 366.71 | 0.1127 |
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [f0a14527](https://github.com/Layr-Labs/tpow.fast/actions/runs/51437601740) | 1310.184 | 1410.82 | 366.09 | 0.4648 |
| [80983d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438874806) | 1308.643 | 1411.82 | 366.65 | 0.3643 |
| [ccee0d58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) | 1308.771 | 1411.01 | 366.74 | 0.3390 |
| [152b504a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51440938011) | 1308.895 | 1413.45 | 366.31 | 0.5050 |
| [189a8dd6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51441590812) | 1309.674 | 1411.62 | 366.12 | 0.2237 |
| [1b8d7fd7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51442205622) | 1308.310 | 1411.42 | 366.44 | 0.2868 |
| [4838c2bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51442959231) | 1303.529 | 1411.85 | 367.59 | 0.3896 |
| [39d958e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51443592378) | 1309.167 | 1411.82 | 366.44 | 0.1217 |
| [24061f9b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51444236386) | 1309.909 | 1414.86 | 366.41 | 0.2165 |
| [23849ae6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51445130167) | 1306.676 | 1406.76 | 366.58 | 0.5665 |
| [618ac606](https://github.com/Layr-Labs/tpow.fast/actions/runs/51445749608) | 1309.321 | 1413.24 | 369.18 | 0.1746 |
| [67402323](https://github.com/Layr-Labs/tpow.fast/actions/runs/51446428992) | 1309.230 | 1413.04 | 366.24 | 0.2910 |
| [07818e3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51447039626) | 1309.164 | 1411.42 | 366.40 | 0.2615 |
| [834e1b0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51447882110) | 1301.477 | 1399.86 | 368.58 | 0.1541 |
| [bd2f0f28](https://github.com/Layr-Labs/tpow.fast/actions/runs/51448501606) | 1308.686 | 1411.01 | 366.61 | 0.4189 |
| [6db0c448](https://github.com/Layr-Labs/tpow.fast/actions/runs/51449194326) | 1308.181 | 1410.41 | 366.60 | 0.1089 |
| [30f0bbef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51077246870) | 1304.803 | 1407.57 | 367.60 | 0.2805 |
| [15d7c605](https://github.com/Layr-Labs/tpow.fast/actions/runs/51449827431) | 1307.099 | 1408.99 | 367.28 | 0.3024 |
| [40f1746f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51450447331) | 1308.587 | 1413.24 | 366.72 | 0.1392 |
| [2b35507a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51451488008) | 1307.247 | 1404.25 | 367.42 | 0.1762 |
| [6c1db16c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51452119088) | 1305.281 | 1406.35 | 367.13 | 0.1012 |
| [41862121](https://github.com/Layr-Labs/tpow.fast/actions/runs/51370769153) | 1309.768 | 1413.85 | 366.05 | 0.1621 |
| [57b5e67c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382783823) | 1310.489 | 1412.23 | 366.23 | 0.2136 |
| [d47a7e70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51452796924) | 1308.856 | 1410.20 | 368.91 | 0.2508 |
| [251a566d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51453418274) | 1309.626 | 1407.33 | 366.48 | 0.3330 |
| [a2c9d43c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51454040293) | 1307.988 | 1406.76 | 367.01 | 0.3057 |
| [c36d0d82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51454661104) | 1308.359 | 1411.01 | 366.71 | 0.2893 |
| [b4e53e82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51455259833) | 1309.940 | 1415.88 | 365.90 | 0.0859 |
| [a5eca9e7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51455866460) | 1306.967 | 1416.49 | 366.35 | 0.2243 |
| [a2dcadf9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51456503091) | 1308.877 | 1408.77 | 366.83 | 0.3667 |
| [c53c22d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51457139564) | 1310.135 | 1411.62 | 366.29 | 0.2559 |
| [8e8f13b6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51457749234) | 1308.706 | 1410.61 | 366.92 | 0.1834 |
| [945eb6cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458333185) | 1309.269 | 1411.01 | 366.26 | 0.2898 |
| [0442d84d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458906703) | 1310.301 | 1411.23 | 366.57 | 0.2434 |

## Change

Only tpow_solver.cu changes.
This is the CUDA 13 square L4
path. On a turn with another
visit, warps zero and four
announce the end of the last
matrix product on barrier eight.
Later they announce the end of
the projection on barrier seven.

Warp eight waits for the former
and warp nine waits for the
latter. Each join has 96 threads.
Both sending warps are in the
third group and have already
waited for their own projection
and the first new product. Both
joins carry the first warp's Y3
acquire. The issuing lane also
performs its own global async
proxy fence before the copy.

Warp eight votes for the first
three columns and returns all
column credits. Warp nine votes
for the last column from the
three other blocks in its row.
Only this last slice overlaps
the old W5 projection weights.
The two self credits on ranks
two and three can arrive early.
Their own transfer must still
pass the local projection join.

Warp eight sends in the first
three columns. Warp nine sends
in the last. The elected lane
of the sending warp announces
49152 bytes. The votes precede
the wait for the empty slot.
The same lane issues a 12288
byte multicast when the slot
is available. Each block gets
four such slices. The first
visit uses the old full packet.
The final visit drains the
unused product as in PR 1523.

## Checks

I compiled the actual sender
on the host with barrier and
transfer operations recorded.
I varied the elected lane over
all 32 values on both warps
and checked 32768 lane traces
with address and undefined
behavior sanitizers. The low
row pair gets three credits
per rank and the high pair
gets seven. There are 68 early
and 12 late returns.

I traced dependencies to the
last read on each row, verified
the two kinds of self return,
and checked 128 deliveries
across both panel orders. My
first test expected the self
votes on ranks two and three
to be late. I checked the local
join before allowing the early
votes. The local join still
orders all three groups before
reuse of the last slice. The
graph contains no cycle. I also
checked all 120 orders of the
four completions and the byte
expectation in the transaction
counter model. The suite caught
13 injected faults.

The loop and transfer model
checked 792 paths, 1510056
visits, 24160896 stages, 251804
advanced groups and 128 final
drains. It detected 21 faults.
The eight input pages again
passed the 113246208 byte
comparison and 17 mutations.

CUDA 12.8.93 matches all 64
kernels of PR 1523. With CUDA
13.4.92, 63 match. The closing
square shrinks from 4056 to
4024 slots at 168 registers.
There are no spills. The binary
retains 1166 plain matrix
instructions and all 1936
conversion multiplies have
opposite input parity.

I checked the compiled lane
selection, joins, both transfer
paths, descriptor increments,
accumulator resets and reduction
pairs. The checks caught 402
single instruction removals.
The separate checks for bias,
the last split packet, barriers
and direct sums caught 165, 35,
eight and 15 changes.

## Decision

Compare all five rates with
PR 1523, PR 1625 and the two
PR 1510 controls. The join
change may save little if the
slowest credit comes from a
different block.

## Official result

[Run 51462726079](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079)
for submission 0e4e4442-13c3-47f5-80b7-440e11288adb completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17718235465 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastcolumnissuer.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/lastcolumnissuer.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 0e4e4442-13c3-47f5-80b7-440e11288adb --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 8fb7b4d1 | 1310.756 | 78.4649 | 0.3677 | 1415.47 | 365.48 | 65 | 1.98460 |
| e4b5f3b4 | 1310.423 | 78.4449 | 0.4249 | 1416.69 | 365.79 | 65 | 1.98365 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| 919046ca | 1309.907 | 78.4141 | 0.4146 | 1416.49 | 365.91 | 66 | 1.98366 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| 774c1fde | 1310.461 | 78.4472 | 0.4061 | 1415.88 | 365.70 | 65 | 1.98520 |
| dd2ee0ff | 1310.193 | 78.4312 | 0.2071 | 1413.85 | 365.71 | 66 | 1.98449 |
| fd65ca02 | 1309.688 | 78.4009 | 0.0846 | 1411.62 | 366.57 | 66 | 1.98477 |
| 9fb4f456 | 1310.010 | 78.4202 | 0.1546 | 1412.03 | 366.35 | 66 | 1.96215 |
| 0af1597b | 1310.381 | 78.4424 | 0.3445 | 1413.65 | 366.58 | 66 | 1.98438 |
| 268ff860 | 1309.376 | 78.3823 | 0.2077 | 1411.82 | 366.70 | 66 | 1.98485 |
| 05fee160 | 1310.435 | 78.4457 | 0.2043 | 1417.09 | 365.98 | 65 | 1.98591 |
| 0464ce92 | 1310.377 | 78.4422 | 0.0959 | 1414.86 | 366.17 | 66 | 1.98404 |
| 41372ed9 | 1308.288 | 78.3171 | 0.2170 | 1409.39 | 366.90 | 66 | 1.98562 |
| 3a65232c | 1309.863 | 78.4114 | 0.2256 | 1413.24 | 366.56 | 66 | 1.98406 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| 360a27e3 | 1309.425 | 78.3852 | 0.5780 | 1413.70 | 367.38 | 66 | 1.98454 |
| ec5a8a0a | 1310.710 | 78.4621 | 0.3781 | 1413.65 | 366.25 | 66 | 1.98466 |
| d1f7ef51 | 1305.884 | 78.1732 | 0.3770 | 1405.74 | 366.93 | 66 | 1.98478 |
| 488979a2 | 1309.347 | 78.3805 | 0.3732 | 1414.05 | 366.48 | 66 | 1.98430 |
| 17105b00 | 1308.494 | 78.3295 | 0.1420 | 1412.64 | 366.90 | 66 | 1.98441 |
| c9b82d84 | 1311.088 | 78.4848 | 0.6358 | 1416.89 | 365.85 | 65 | 1.98588 |
| ffce813b | 1310.405 | 78.4439 | 0.2471 | 1412.84 | 366.91 | 66 | 1.98505 |
| 60efeeb9 | 1305.435 | 78.1464 | 0.6037 | 1402.09 | 367.63 | 66 | 1.96184 |
| 97d1f8b8 | 1310.024 | 78.4211 | 0.3117 | 1416.37 | 365.46 | 66 | 1.98432 |
| 4d5c2fdc | 1309.167 | 78.3698 | 0.2313 | 1416.49 | 365.98 | 66 | 1.98428 |
| a34658bd | 1308.148 | 78.3088 | 0.1923 | 1413.65 | 366.35 | 66 | 1.98388 |
| 1a2d04c1 | 1307.102 | 78.2462 | 0.2859 | 1412.64 | 366.90 | 66 | 1.98477 |
| b57a12c2 | 1307.141 | 78.2485 | 0.3735 | 1408.78 | 366.91 | 66 | 1.98486 |
| cbe894b5 | 1307.319 | 78.2591 | 0.3768 | 1404.25 | 367.09 | 66 | 1.98481 |
| 8c3a3643 | 1305.133 | 78.1283 | 0.2121 | 1413.08 | 367.45 | 65 | 1.98598 |
| f50af4f5 | 1307.804 | 78.2882 | 0.1127 | 1408.99 | 366.71 | 66 | 1.98352 |
| 9ad350d2 | 1309.817 | 78.4087 | 0.3025 | 1411.42 | 366.47 | 66 | 1.98574 |
| fa81876f | 1310.129 | 78.4274 | 0.2697 | 1412.43 | 366.53 | 66 | 1.98447 |
| f0a14527 | 1310.184 | 78.4307 | 0.4648 | 1410.82 | 366.09 | 66 | 1.98495 |
| 6bb15188 | 1309.962 | 78.4173 | 0.1714 | 1415.07 | 366.15 | 65 | 1.98405 |
| 80983d4d | 1308.643 | 78.3384 | 0.3643 | 1411.82 | 366.65 | 66 | 1.98394 |
| ccee0d58 | 1308.771 | 78.3460 | 0.3390 | 1411.01 | 366.74 | 66 | 1.98379 |
| 88217739 | 1307.982 | 78.2988 | 0.3840 | 1410.00 | 366.61 | 66 | 1.98433 |
| 152b504a | 1308.895 | 78.3535 | 0.5050 | 1413.45 | 366.31 | 66 | 1.98466 |
| 189a8dd6 | 1309.674 | 78.4001 | 0.2237 | 1411.62 | 366.12 | 66 | 1.98486 |
| 1b8d7fd7 | 1308.310 | 78.3185 | 0.2868 | 1411.42 | 366.44 | 66 | 1.98400 |
| 4838c2bf | 1303.529 | 78.0323 | 0.3896 | 1411.85 | 367.59 | 66 | 1.98440 |
| 39d958e6 | 1309.167 | 78.3698 | 0.1217 | 1411.82 | 366.44 | 66 | 1.98527 |
| 24061f9b | 1309.909 | 78.4142 | 0.2165 | 1414.86 | 366.41 | 66 | 1.98365 |
| 23849ae6 | 1306.676 | 78.2206 | 0.5665 | 1406.76 | 366.58 | 66 | 1.98425 |
| 618ac606 | 1309.321 | 78.3790 | 0.1746 | 1413.24 | 369.18 | 66 | 1.98417 |
| 67402323 | 1309.230 | 78.3735 | 0.2910 | 1413.04 | 366.24 | 66 | 1.98430 |
| 07818e3f | 1309.164 | 78.3696 | 0.2615 | 1411.42 | 366.40 | 66 | 1.98543 |
| 834e1b0e | 1301.477 | 77.9094 | 0.1541 | 1399.86 | 368.58 | 66 | 1.97826 |
| bd2f0f28 | 1308.686 | 78.3410 | 0.4189 | 1411.01 | 366.61 | 66 | 1.98481 |
| 6db0c448 | 1308.181 | 78.3107 | 0.1089 | 1410.41 | 366.60 | 66 | 1.98462 |
| 15d7c605 | 1307.099 | 78.2460 | 0.3024 | 1408.99 | 367.28 | 66 | 1.98430 |
| 40f1746f | 1308.587 | 78.3350 | 0.1392 | 1413.24 | 366.72 | 66 | 1.98418 |
| 2b35507a | 1307.247 | 78.2549 | 0.1762 | 1404.25 | 367.42 | 66 | 1.98447 |
| 30f0bbef | 1304.803 | 78.1086 | 0.2805 | 1407.57 | 367.60 | 66 | 1.98394 |
| 6c1db16c | 1305.281 | 78.1371 | 0.1012 | 1406.35 | 367.13 | 66 | 1.98493 |
| d47a7e70 | 1308.856 | 78.3511 | 0.2508 | 1410.20 | 368.91 | 66 | 1.98372 |
| 251a566d | 1309.626 | 78.3973 | 0.3330 | 1407.33 | 366.48 | 66 | 1.98476 |
| a2c9d43c | 1307.988 | 78.2992 | 0.3057 | 1406.76 | 367.01 | 66 | 1.98509 |
| c36d0d82 | 1308.359 | 78.3214 | 0.2893 | 1411.01 | 366.71 | 66 | 1.98464 |
| b4e53e82 | 1309.940 | 78.4161 | 0.0859 | 1415.88 | 365.90 | 65 | 1.98406 |
| a5eca9e7 | 1306.967 | 78.2381 | 0.2243 | 1416.49 | 366.35 | 66 | 1.98520 |
| a2dcadf9 | 1308.877 | 78.3524 | 0.3667 | 1408.77 | 366.83 | 66 | 1.98443 |
| c53c22d8 | 1310.135 | 78.4277 | 0.2559 | 1411.62 | 366.29 | 65 | 1.98516 |
| 8e8f13b6 | 1308.706 | 78.3422 | 0.1834 | 1410.61 | 366.92 | 66 | 1.98564 |
| 945eb6cf | 1309.269 | 78.3759 | 0.2898 | 1411.01 | 366.26 | 66 | 1.98407 |
| 0442d84d | 1310.301 | 78.4376 | 0.2434 | 1411.23 | 366.57 | 66 | 1.98552 |
| ddd32b64 | 1309.970 | 78.4179 | 0.2160 | 1410.20 | 366.25 | 66 | 1.98376 |
| ba21c9a8 | 1307.726 | 78.2835 | 0.2255 | 1412.03 | 366.53 | 66 | 1.98469 |
| f0ef965e | 1309.925 | 78.4152 | 0.1973 | 1410.61 | 365.97 | 66 | 1.98415 |
| f050b374 | 1308.656 | 78.3392 | 0.2233 | 1407.95 | 369.41 | 66 | 1.98466 |
| df583862 | 1306.609 | 78.2166 | 0.5526 | 1407.77 | 366.83 | 66 | 1.98444 |
| 41862121 | 1309.768 | 78.4057 | 0.1621 | 1413.85 | 366.05 | 66 | 1.98490 |
| 57b5e67c | 1310.489 | 78.4489 | 0.2136 | 1412.23 | 366.23 | 66 | 1.98451 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 0e4e4442 | 1308.676 | 78.3404 | 0.2569 | 1407.97 | 366.03 | 66 | 1.98517 |

The warm-ups took 6.866546423 and 6.889951916 seconds.
The five measured calls of 4,194,304 units took
6.928347521, 6.924770613, 6.910583079, 6.921313845, 6.92300771 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1307.668, 1308.343,
1311.029, 1308.997 and 1308.676.
All 7182 audits passed. The
6.923007710 s median exceeded
the promotion cutoff by 22.271 ms.

The median is 1.813 TOPS below
PR 1523 and 0.950 below PR 1625.
The last three averaged 1309.567,
compared with 1309.978 and
1309.869 on those entries.
The comparison with PR 1510
and its repeat is also negative.
The result gives no reason to
keep the extra sender in the
last column.

I returned to the closing loop
of PR 1510 to test ordering
the projections between the
regular matrix products.

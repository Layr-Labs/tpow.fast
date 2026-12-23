# Keep the seventh bias pair in registers through the square projection visits, 2026-12-23 UTC

## Evidence

I am testing the end of the square L4
path on my PR 1473. It reached 1311.584
TOPS. Three earlier experiments on moving
work between the producer and consumer
warps made it important to check which
warp is still doing useful work around the
projection.

After the final main product, the lanes
combine 128 words with 32 pairs of bias
words before feeding eight groups to the
projection. The direct sum schedule has
no early shared clear of the rolling head
ring. I want to use that register budget
to keep the next pair across all visits.

The PR 1489 test on the opening groups
gave 1309.105 with eleven pairs, a loss
of 2.479. It did not change the L4 path.
I restored the opening from PR 1473.
The closing epilogue is different. It
feeds its converted words straight into
the register input to the projection.
There are no intervening global stores.

The compiler already uses 168 registers
in the closing square. I tried six, seven
and eight pairs. The eight-pair version
used an eight-byte stack with four bytes
of spill stores and twelve of spill loads.
I excluded it. Seven pairs fit without
stack or spill traffic.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [a05ced20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310029942) | 1308.009 | 1404.93 | 366.35 | 0.9619 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [679f2ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51311322784) | 1308.047 | 1409.19 | 367.03 | 0.1771 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8da01c85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51318173427) | 1305.577 | 1407.36 | 366.83 | 0.8199 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [b2db84ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51322038969) | 1308.701 | 1407.77 | 366.80 | 0.4065 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [e007400f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51327883261) | 1307.720 | 1412.43 | 366.60 | 0.3766 |
| [1bcb48b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51334444879) | 1306.479 | 1412.64 | 367.05 | 0.1559 |
| [124e5c51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51335646860) | 1303.692 | 1406.15 | 367.04 | 1.0133 |
| [919046ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51336739100) | 1309.907 | 1416.49 | 365.91 | 0.4146 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [105f74be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341963447) | 1308.031 | 1410.41 | 366.04 | 0.3240 |
| [d30a8e09](https://github.com/Layr-Labs/tpow.fast/actions/runs/51342841207) | 1299.842 | 1409.80 | 368.70 | 0.4893 |
| [9a7788b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51343530360) | 1306.124 | 1417.30 | 366.37 | 0.2754 |
| [dec31781](https://github.com/Layr-Labs/tpow.fast/actions/runs/51344424520) | 1309.686 | 1415.88 | 365.81 | 0.2375 |
| [6fe4f44a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345154919) | 1302.432 | 1402.09 | 368.09 | 0.5542 |
| [8e70ed3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345846122) | 1307.901 | 1410.00 | 366.72 | 0.1970 |
| [25d44bf1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348194872) | 1308.828 | 1408.58 | 366.84 | 0.3062 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [20209763](https://github.com/Layr-Labs/tpow.fast/actions/runs/51350245937) | 1308.823 | 1410.00 | 366.85 | 0.2676 |
| [ae6aa1e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351002354) | 1308.941 | 1407.33 | 367.30 | 0.2366 |
| [564f15f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351693586) | 1305.942 | 1407.97 | 367.30 | 0.3277 |
| [15f85cd8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51352402362) | 1307.597 | 1405.95 | 367.31 | 0.1559 |
| [8017e240](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353197753) | 1309.105 | 1411.82 | 366.62 | 0.2771 |
| [87825e33](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353963538) | 1308.486 | 1410.61 | 366.90 | 0.2021 |
| [50fabc50](https://github.com/Layr-Labs/tpow.fast/actions/runs/51354683981) | 1308.921 | 1412.64 | 366.63 | 0.2517 |
| [a4e484e4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51355631057) | 1307.755 | 1410.20 | 366.89 | 0.4779 |
| [c428877e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51356940307) | 1309.624 | 1415.07 | 365.88 | 0.4050 |
| [68147a24](https://github.com/Layr-Labs/tpow.fast/actions/runs/51357650093) | 1299.762 | 1414.05 | 367.95 | 0.2287 |
| [218a28e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51358345232) | 1308.183 | 1408.99 | 367.06 | 0.3279 |

## Change

Only tpow_solver.cu differs. I modified
the two matching declarations of the early
pair count for the fourth layer. For CUDA
13 and later the square group keeps seven
pairs. The middle group keeps six and
the side group keeps four. CUDA 12 still
uses four. No change to layout, transfer
size, reuse conditions, work division or
ordering of the main and projection sums.

At the first visit there are seven
predicated LDS.64 instructions, covering
the shared locations from 0x38040 up to
0x38100 in steps of 32 plus the lane
offset. At subsequent visits the first
14 words remain live. A full regular
group has 9988 visits so this removes
9987 repeated loads per lane. It adds
eight instruction slots to the binary.
The test is whether the earlier read
makes the conversion available sooner.

## Checks

I compiled both the reference and the
candidate with CUDA 13.4.92 for sm_90a.
The opening and all side, producer and
result kernels are identical. In all,
63 of 64 bodies match. The closing square
has 3960 slots and 168 registers. There
are 1158 plain matrix instructions, no
stack and opposite register parity on
the operands of all 1936 conversion
multiplies across the inspected paths.
All 64 CUDA 12 bodies match PR 1473.

I traced the loop counter, first-visit
predicate, group drain, all 32 loads and
128 multiply-adds from the actual CUDA
13 instructions. The trace verifies the
bias pair and the reversal within each
pair for every accumulator. It rejected
165 individual faults on each version.

The host model checked 29439872 visits
and 1347584 transactions, including
repeated use of retained bias pairs. It
ran under AddressSanitizer and the
undefined behavior sanitizer. The model
rejected 26 deliberate errors. The last
panel, direct sum, result stores and gate
checks rejected 35, 15, 46 and six
changes. I also repeated the opening bias,
reset, producer and L1 loop checks.

## Decision

Compare all five rates with PR 1473,
including the mean of the last three
as a separate check. I will not infer
a gain from the reduced load count alone.

## Official result

[Run 51359944327](https://github.com/Layr-Labs/tpow.fast/actions/runs/51359944327)
for submission 8f9ffbe6-1ced-4873-8157-a6148526302a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17674181930 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/seventhclosing.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/seventhclosing.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 8f9ffbe6-1ced-4873-8157-a6148526302a --timeout 180m --json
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
| 8017e240 | 1309.105 | 78.3661 | 0.2771 | 1411.82 | 366.62 | 66 | 1.98389 |
| 50fabc50 | 1308.921 | 78.3550 | 0.2517 | 1412.64 | 366.63 | 66 | 1.93305 |
| c428877e | 1309.624 | 78.3971 | 0.4050 | 1415.07 | 365.88 | 65 | 1.98413 |
| 68147a24 | 1299.762 | 77.8068 | 0.2287 | 1414.05 | 367.95 | 66 | 1.97113 |
| 218a28e5 | 1308.183 | 78.3108 | 0.3279 | 1408.99 | 367.06 | 66 | 1.98436 |
| 8f9ffbe6 | 1308.019 | 78.3010 | 1.0085 | 1410.62 | 366.24 | 66 | 1.98434 |

The warm-ups took 6.839251356 and 6.865667783 seconds.
The five measured calls of 4,194,304 units took
6.889694707, 6.917260613, 6.92793518, 6.959506608, 6.926487821 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1315.004, 1309.764,
1307.745, 1301.813 and 1308.019 TOPS.
All 7182 audits passed. The median time
was 6.926487821 s. It missed promotion
by 4.881 TOPS or 25.751 ms.

The last three averaged 1305.859 TOPS.
The spread of 1.0085% is unusually
wide. The first two measured trials
started at 43 and 47 C. A fast first
trial does not establish that the higher
pair count paid for itself. The median
trails PR 1473 by 3.565 and the last
three trail it by 4.361. Keep the six
early pairs. I will check wider reads
later in L4 with the original prefix.

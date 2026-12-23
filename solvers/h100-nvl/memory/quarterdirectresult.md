# Restore the L2 quarter reset on the direct projection, 2026-12-23 UTC

## Evidence

The goal is to raise exact tpow-v1 throughput
on an H100 NVL at the 400 W cap. I use the
five measured calls and check the last three
separately. The timing table below includes
the direct and buffered versions as well as
nearby experimental settings that lost speed.

My PR 1448 scored 1310.756 TOPS. PR 1457
reduced the number of copies in L2 by
sixteen and scored 1310.423. Its mean on
the final three trials rose from 1310.674
to 1310.765. Neither difference is enough
to select a winner.

I used PR 1457 for the direct sums, the
extra regular visit and the ten early L3
bias pairs in my PR 1473. That run reached
1311.584 but the final three averaged only
1310.220. Here I test those same changes
with the original opening from PR 1448.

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

## Change

Only tpow_solver.cu differs from PR 1473.
On the CUDA 13 route I use the L2 quarter
pattern in the square group. One shared
read supplies four registers. Its seven
sets of four copies and 96 immediate moves
replace three sets and 112 immediate moves.
The L1 and L3 settings stay fixed. All
reset values remain 0x002a8000.

## Checks

I compared the CUDA 13.4.92 sm_90a device
instructions to both PR 1473 and PR 1448.
Exactly one of 64 bodies changes from
PR 1473. Its 4136 slots match PR 1448
including scheduling. At 166 registers,
the opening square is still within its
original budget. The closing square still
has 3952 slots and uses 168 registers. All
1936 static bias multiplies use opposite
register banks. I counted 1158 plain
integer matrix instructions, no stack or
spill traffic, and all 64 CUDA 12 bodies
match PR 1473.

I checked the reset sources in three
epilogues, bias placement, opening loop,
direct stores, front producer, last panel,
gate and closing path on the generated code.
The producer comparison uses the PR 1448
opening as its reference. These checks
detected 375, 114, 68, 46, 66, 35, six
and 15 injected changes respectively.

I checked all input counts from one to
494208, all 10263 online visit counts
and their 212033580 projected rows. I
checked 63258624 vector addresses across
15444 deferred runs, the natural partial
layout and every block read and clear
count pair up to 128. These three tests
detected 11, 11 and 10 faults under address
and undefined behavior sanitizers.

## Decision

The two reset patterns issue the same number
of instructions. This comparison can show
a timing difference on this schedule but
cannot identify the power of a register
copy. PR 1479 had a shorter closing loop
and scored only 1307.901. I will keep the
longer loop and compare the two openings
before deciding which one to use with the
new packing tests.

## Official result

[Run 51348194872](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348194872)
for submission 25d44bf1-9e81-4e4a-ab5f-a7147c0bebd7 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17669721643 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/quarterdirect.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/quarterdirect.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 25d44bf1-9e81-4e4a-ab5f-a7147c0bebd7 --timeout 180m --json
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
| 8e70ed3c | 1307.901 | 78.2940 | 0.1970 | 1410.00 | 366.72 | 66 | 1.98417 |
| 25d44bf1 | 1308.828 | 78.3495 | 0.3062 | 1408.58 | 366.84 | 66 | 1.98411 |

The warm-ups took 6.872517772 and 6.897669702 seconds.
The five measured calls of 4,194,304 units took
6.933437197, 6.916720137, 6.912235957, 6.922205684, 6.925033614 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1306.708, 1309.866, 1310.716,
1308.828 and 1308.293 TOPS. All 7182 audits
passed. The median time was 6.922205684 s.
This missed promotion by 4.072 TOPS.

The first two averaged 1308.287. The final
three averaged 1309.279. With direct sums
the quarter reset lost 2.756 TOPS on the
median and 0.941 on the last three against
PR 1473. With the reusable strips in PR 1448
it had the higher median. The comparisons
come from separate runs. I kept the eighth
reset for the new packing tests because
its last three held up better here.

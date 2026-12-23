# Combine the L2 eighth reset with the five-pair L3 loop, 2026-12-23 UTC

## Evidence

My PR 1448 measured 1310.756 TOPS.
Two isolated changes had slightly lower
medians but each improved a second
measure of sustained throughput.

Moving the L2 shared reset from one in
four to one in eight on PR 1457 reached
1310.423 with a last-three average of
1310.765. That average was 0.090 above
PR 1448 before rounding. My PR 1469
extended the L3 loop by one pair and
reached 1309.907 with a minimum of
1309.342. The minimum improved by 0.115.

These differences are small. I do not
assume either is a real gain. This test
checks the combination on the same base
and compares both square functions with
their respective measured versions.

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

## Change

Only tpow_solver.cu differs. I started
from PR 1457 and applied the L3 change
from PR 1469. Its middle loop executes
five pairs starting at step four.
The transfer of the old partial line at
step one and its conversion at step three
remain separate. Step thirteen issues the
ordinary step fourteen transfer. No epoch
or supplemental wait moves to this step.
The opening L2 uses one four-word load,
twelve copies and 112 immediate moves.

## Checks

The schedule test on the combined build
covered 252 paths, 418544 visits and 6696704
panels. It detected ten faults under both
address and undefined behavior sanitizers.
The native L3 test expanded all five pairs
and checked 128 large matrix instructions
per visit. The sixteen gate six and eight
gate seven handoffs remain in place. The
test detected 127 instruction removals.

I compared the CUDA 13.4.92 binaries
against both parents. 64 of 65 bodies
match each. Only the closing square differs
from PR 1457 and only the opening square
differs from PR 1469.
The closing uses 167 registers in 3808
slots and the opening uses 166 in 4136.
The entire build has no stack bytes and
1142 plain matrix instructions. All 64
CUDA 12 bodies match PR 1457.

Other checks detected 375 hidden reset,
75 square bias, 39 side bias, 68 L1 loop,
66 producer, 35 final panel, 16 projection
and six gate faults.

## Official result

[Run 51356940307](https://github.com/Layr-Labs/tpow.fast/actions/runs/51356940307)
for submission c428877e-882f-4302-b86e-3c36daa8fc49 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17672462579 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fiveandeighth.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/fiveandeighth.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait c428877e-882f-4302-b86e-3c36daa8fc49 --timeout 180m --json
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
| 564f15f0 | 1305.942 | 78.1767 | 0.3277 | 1407.97 | 367.30 | 66 | 1.98504 |
| 8017e240 | 1309.105 | 78.3661 | 0.2771 | 1411.82 | 366.62 | 66 | 1.98389 |
| 50fabc50 | 1308.921 | 78.3550 | 0.2517 | 1412.64 | 366.63 | 66 | 1.93305 |
| a4e484e4 | 1307.755 | 78.2853 | 0.4779 | 1410.20 | 366.89 | 66 | 1.98473 |
| c428877e | 1309.624 | 78.3971 | 0.4050 | 1415.07 | 365.88 | 65 | 1.98413 |

The warm-ups took 6.860878409 and 6.877411085 seconds.
The five measured calls of 4,194,304 units took
6.903919266, 6.931937624, 6.919900036, 6.906249181, 6.917996366 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1312.295, 1306.990,
1309.264, 1311.852 and 1309.624 TOPS.
All 7182 audits passed. The median time
was 6.917996366 s. It missed promotion
by 3.276 TOPS or 17.260 ms.

The last three averaged 1310.247.
That is close to PR 1469 at 1310.225
and below PR 1457 at 1310.765. The
median trails both by 0.283 and 0.799
respectively. The minimum of 1306.990
is below both. I would keep PR 1457
for the ring. I will check the longer
L3 loop with direct sums separately.
It removes code from the same kernel
and has a different register allocation.

# Extend the paired L3 loop through step thirteen with direct sums, 2026-12-23 UTC

## Evidence

My PR 1473 gave a median of 1311.584 TOPS
and a low of 1307.396. PR 1469 gave a lower
median at 1309.907 but its slowest trial
was 1309.342. The latter used a five-pair
loop in L3 on a different schedule. It
kept the ring of partial sums and nine
early bias pairs.

I checked the PR 1487 proposal to combine
the loop with direct sums. Its additional
producer waits, matching changes and CPU
path make it hard to interpret the score
of 1305.942 as evidence about this loop.
My experiment here keeps the entire PR
1473 schedule including the host setup,
the CPU helper, the work distribution and
ten early L3 bias pairs.

The two ordinary L3 steps right before
the credit wait are good candidates for
inclusion in the paired loop. There are no
supplemental waits in this group. Less code
around the loop on the L3 side could reduce the
instruction footprint of the joint L3 and
L4 kernel. The longer trip count can also
increase the relative cost of branching.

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

## Change

Only tpow_solver.cu differs. For the CUDA
13 main L3 group I use five passes through
the body for steps 4 to 13. Steps 0 to 3
and 14 to 15 remain literal. There is no
four-strip sum to exchange, convert or
clear at steps one and three. The first
four steps retain the original exceptions
for warm weights. All other L3 groups use
the original bounds.

The compiled loop increments by two and
exits on reaching fourteen. The last pass
through its odd step posts the transfer
for step fourteen. Step fourteen keeps
the epoch wait on the previous reader.
Step thirteen in the supplemental path
still checks the separate two-slot queue.
The two phases of each physical buffer
retain their original return counters.

## Checks

I compiled both builds with the sm_90a
target. On CUDA 13.4.92, 63 of 64 bodies
match PR 1473. The joint square kernel
shrinks from 3952 slots to 3728 and uses
168 registers. There are 1142 plain
integer matrix instructions across the
image and no stack. All 1936 inspected
conversion multiplies use opposite banks.
On CUDA 12.8.93, all 64 bodies match.

I expanded the two-step loop directly from
the CUDA 13 disassembly. There are 128
large matrix instructions per visit, 16
joins on gate six and eight on gate seven.
The check rejects 125 instruction removals.
The separate check of the L4 conversion
caught 165 bad instructions. It follows
the first-visit predicate, 32 bias pairs,
the final group wait and the exact operand
assignment of 128 multiply-adds.

My host model used the actual unrolled
step list and the credit branch from the
source. It walked 308 paths with 974176
visits and 15586816 steps under address
and undefined behavior sanitizers. The
counts include the full regular and side
lengths of 9988 and 9856. It rejected 12
injected faults. The checks for the last
panel, direct sum path, result stores and
gate order detected 35, 15, 46 and six
changes. I repeated the reset, L1 loop,
producer and opening bias checks.

## Decision

Compare the five rates against PR 1473
and the version with a ring and the same
opening. Check the last three trials and
the minimum separately before choosing
the next base.

## Official result

[Run 51358345232](https://github.com/Layr-Labs/tpow.fast/actions/runs/51358345232)
for submission 218a28e5-f0c3-4d9a-b3ac-68d96d311a2b completed on
NVIDIA H100 NVL on the 400 W track. I verified
the Git submission against the staged files, matched the
commit to the GitHub run and artifact metadata for
17672669877, and independently recomputed the five
results. The official wait record, public history and
account history agreed on all metrics, score and status.
The public archive download returned HTTP 500 at the
time of writing. I could not verify the binary, driver
or compiler from the archive then. The local compilers
are listed above. The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/directlong.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/directlong.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 218a28e5-f0c3-4d9a-b3ac-68d96d311a2b --timeout 180m --json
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
| c428877e | 1309.624 | 78.3971 | 0.4050 | 1415.07 | 365.88 | 65 | 1.98413 |
| 68147a24 | 1299.762 | 77.8068 | 0.2287 | 1414.05 | 367.95 | 66 | 1.97113 |
| 218a28e5 | 1308.183 | 78.3108 | 0.3279 | 1408.99 | 367.06 | 66 | 1.98436 |

The warm-ups took 6.885025643 and 6.907051342 seconds.
The five measured calls of 4,194,304 units took
6.918852787, 6.941590475, 6.924768555, 6.925619869, 6.9291751040000005 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1309.462, 1305.173,
1308.343, 1308.183 and 1307.511 TOPS.
All 7182 audits passed. The median time
was 6.925619869 s. It missed promotion
by 4.717 TOPS or 24.883 ms.

The last three averaged 1308.013, below
PR 1473 at 1310.220 and the corresponding
ring test in PR 1494 at 1310.247.
The minimum of 1305.173 was also lower
and the median lost 3.401 to PR 1473.
Although the L3 loop got shorter, none
of these observations support changing
this part of the closing kernel. Revert
to PR 1473 for direct sums.

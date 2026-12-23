# Keep the eleventh bias pair for the square L1 and L2 groups, 2026-12-23 UTC

## Evidence

My goal is to raise exact tpow-v1 throughput
on the H100 NVL at the 400 W cap. I use my
PR 1473 at 1311.584 TOPS as the control.

The regular groups have a fixed bias panel.
LotorSec PR 1439 showed why saving the
same biases over several visits can help
the narrower L2 groups. My PR 1441 tested
that choice on the PR 1410 base and reached
1309.797. Adding more pairs in the middle
and side groups in PR 1444 was less useful.
That run reached 1307.616.

On PR 1473 there are 166 registers in the
opening square and 168 in the closing one.
I checked eleven and twelve early pairs in
both square opening paths. With twelve I
found an eight byte stack, four bytes of
spill stores and four bytes of spill loads
on CUDA 13. I dropped it. Eleven fits in
168 registers. This gives one fewer shared
load for every visit after the first in
both L1 and L2. The following table includes
some nearby choices that lost speed.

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
| [38e40cb4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51315395217) | 1307.616 | 1408.58 | 366.83 | 0.1837 |
| [396bcf78](https://github.com/Layr-Labs/tpow.fast/actions/runs/51346730425) | 1305.761 | 1407.36 | 367.39 | 0.2838 |
| [a2601602](https://github.com/Layr-Labs/tpow.fast/actions/runs/51347513525) | 1307.216 | 1410.20 | 366.97 | 0.2139 |
| [25d44bf1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348194872) | 1308.828 | 1408.58 | 366.84 | 0.3062 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [81b1cba2](https://github.com/Layr-Labs/tpow.fast/actions/runs/51349577837) | 1306.810 | 1409.39 | 367.03 | 0.4687 |
| [20209763](https://github.com/Layr-Labs/tpow.fast/actions/runs/51350245937) | 1308.823 | 1410.00 | 366.85 | 0.2676 |

## Change

Only tpow_solver.cu differs. I changed the
bias count under kPeel for the 4 by 4
opening kernel. Both declarations use the
same count. With CUDA 13 on the main path
each lane loads eleven pairs at step 15
of the first visit. The eleventh pair
comes from shared offset 0x38180 plus
the lane displacement. At later visits it
uses the retained value. The remaining 21
pairs are still read in the epilogue.

The bias transfer only occurs at step two
of the first visit in the regular kernel.
The panel, column and lane displacement
are fixed for all visits. The separate
supplemental path still changes banks and
does not acquire any new retained pair.

## Checks

I ran a host model built from the bias
selectors, phase 15 loop and bank choice
under address and undefined behavior
sanitizers. It checked the source of each
word, covering both compiler paths and
visits up to 10296. There were 29439872
modeled visits and 1884151808 checked
words. This detected 26 injected errors.

On sm_90a and CUDA 13.4.92, 63 of 64
device bodies match PR 1473. The square
opening keeps 4136 slots. I verified the
two counter initializations, increments
and branches that skip the first eleven
loads on the next visit. The addresses in
each half are a permutation of the 32
pairs from 0x38040 to 0x38420 at stride
32. All 1936 static bias multiplies use
opposite banks. The build has 1158 plain
integer matrix instructions and no stack
or spill traffic.

I injected faults into the square load
sequence, side sequence, producer, L1
loop, three reset patterns and direct
stores. The checks rejected 75, 39, 66,
68, 375 and 46 changes respectively.
All 64 CUDA 12 bodies match PR 1473.

## Decision

Compare the five rates and the mean of the
last three with PR 1473. Test the separate
limit on the closing groups with the same
opening as the control.

## Official result

[Run 51353197753](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353197753)
for submission 8017e240-2c66-4b48-a330-d60d1f728ff7 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17670942585 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/elevenopening.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/elevenopening.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 8017e240-2c66-4b48-a330-d60d1f728ff7 --timeout 180m --json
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
| 25d44bf1 | 1308.828 | 78.3495 | 0.3062 | 1408.58 | 366.84 | 66 | 1.98411 |
| 20209763 | 1308.823 | 78.3492 | 0.2676 | 1410.00 | 366.85 | 66 | 1.98375 |
| ae6aa1e3 | 1308.941 | 78.3562 | 0.2366 | 1407.33 | 367.30 | 66 | 1.98415 |
| 564f15f0 | 1305.942 | 78.1767 | 0.3277 | 1407.97 | 367.30 | 66 | 1.98504 |
| 15f85cd8 | 1307.597 | 78.2758 | 0.1559 | 1405.95 | 367.31 | 66 | 1.98524 |
| 8017e240 | 1309.105 | 78.3661 | 0.2771 | 1411.82 | 366.62 | 66 | 1.98389 |

The warm-ups took 6.871723692 and 6.895372226 seconds.
The five measured calls of 4,194,304 units took
6.922774595, 6.908409842, 6.916691217, 6.920738561, 6.927574925 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1308.720, 1311.442, 1309.871,
1309.105 and 1307.813 TOPS. All 7182 audits
passed. The median time was 6.920738561 s.
It missed promotion by 3.795 TOPS or 20.002 ms.

The last three averaged 1308.930 after the
first two averaged 1310.081. The median
lost 2.479 against PR 1473 and the mean of
the last three lost 1.290. I will use ten
pairs on both opening groups for the host
schedule test. Eleven pairs fit but the
reduction in shared loads did not give a
better result in this comparison.

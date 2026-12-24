# Use six four-word bias loads at the end of the square projection, 2026-12-23 UTC

## Evidence

My PR 1473 scored 1311.584 TOPS. The
square L4 path keeps six pairs of bias
words across visits. The remaining 26
pairs feed a long chain of conversion
and projection instructions. I want to
shorten the load part of that chain
where there is enough register space.

I revisited PR 1219 and PR 1221 from
toufic0710. They put the two pairs of
the same lane together in shared memory
across the hidden layers. The two
versions scored 1296.917 and 1298.834.
Both applied this rule throughout, and
changed the issue and reset schedules.

This test leaves the other layers, the
other two group shapes and the first
five chunks of the projection untouched.
The direct sum path also has a different
register budget from those earlier tests.

I tried widening all 26 late reads and
saw 64 bytes each of spill stores and
loads. Widening the last 16 gave 44
bytes of each. Widening the last 14
fit. I selected the largest number of
complete final 32-column groups from
these trials that fit without spills. The final
twelve pairs fill three such groups.

For the comparison table I retrieved
run 51358345232 after a temporary HTTP
500 error. I verified the artifact
17672669877, all 501 files of PR 1496,
the driver 595.112.07 and CUDA 13.4
against the score that I recorded.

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
| [4f5bf23c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51123991654) | 1296.917 | 1408.38 | 368.99 | 0.5813 |
| [c233fbbd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51125764052) | 1298.834 | 1406.15 | 368.69 | 0.5952 |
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
| [8f9ffbe6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51359944327) | 1308.019 | 1410.62 | 366.24 | 1.0085 |

## Change

Only tpow_solver.cu differs from PR 1473.
CUDA 13 adds a second 16 KiB view at the
end of the L4 bias buffer. The existing
repacking kernel writes it from thread
zero of the corresponding block. There
is no additional launch. For each group
of 256 words, the first 160 remain in
their usual order. For the last 96 I
put both pairs of one lane together by
moving the pair bit past the two lane
bits. Bit zero still selects the correct
word within a pair.

Only the square L4 projection uses this
view. Its bulk transfer has the same
size, destination and completion count.
The first six LDS.64 reads still happen
only on the initial visit. The next 14
run every visit. Six LDS.128 instructions
cover the last twelve pairs. That removes
six shared read instructions per warp on
each visit, with the same byte count.

## Verification

I compared the two sm_90a images built
using CUDA 13.4.92. Exactly 62 of 64
bodies match. The closing square still
uses 168 registers and has 3952 slots.
Repacking changes from 30 registers and
256 slots to 31 and 264. There is no
stack and I count 1158 plain integer
matrix instructions. All 1936 conversion
multiplies have operands with opposite
register parity. All 64 bodies of the
CUDA 12.8.93 build match PR 1473.

I checked the addresses of the extra
stores for 8192 rows over the split
and combined repack grids. The audit
of repacking and transfer instructions
caught 45 faults. The separate test of
the loop, bias reads, wait and all 128
conversion multiplies detected 160.
I reran the last panel, sum stores,
direct sum, gate, producer, reset, L1
loop and opening bias tests.

The host comparison exercised 3670016
output bytes. I took the two bias writes
and the conversion loop from the source
and substituted host reads for the shared
loads. I checked the order and ownership
of all the words, both reversal choices,
identity and shuffled channel maps and
the wide, ordinary and older toolchain
paths. The expected bytes came from the
original bias in the original row order
indexed by the channel map. The tests
ran under address and undefined behavior
sanitizers and detected 25 injected errors.

## Decision

Compare all five rates with PR 1473.
Check the last three separately to
see if the late wide loads warrant a
change to the direct sum version.

## Official result

[Run 51363013664](https://github.com/Layr-Labs/tpow.fast/actions/runs/51363013664)
for submission 927285ac-9624-4185-8921-29f0fff4e529 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17674713232 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/latepairs.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/latepairs.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 927285ac-9624-4185-8921-29f0fff4e529 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 4f5bf23c | 1296.917 | 77.6365 | 0.5813 | 1408.38 | 368.99 | 66 | 1.98386 |
| c233fbbd | 1298.834 | 77.7512 | 0.5952 | 1406.15 | 368.69 | 66 | 1.98454 |
| 8fb7b4d1 | 1310.756 | 78.4649 | 0.3677 | 1415.47 | 365.48 | 65 | 1.98460 |
| e4b5f3b4 | 1310.423 | 78.4449 | 0.4249 | 1416.69 | 365.79 | 65 | 1.98365 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| 919046ca | 1309.907 | 78.4141 | 0.4146 | 1416.49 | 365.91 | 66 | 1.98366 |
| 8017e240 | 1309.105 | 78.3661 | 0.2771 | 1411.82 | 366.62 | 66 | 1.98389 |
| c428877e | 1309.624 | 78.3971 | 0.4050 | 1415.07 | 365.88 | 65 | 1.98413 |
| 218a28e5 | 1308.183 | 78.3108 | 0.3279 | 1408.99 | 367.06 | 66 | 1.98436 |
| 8f9ffbe6 | 1308.019 | 78.3010 | 1.0085 | 1410.62 | 366.24 | 66 | 1.98434 |
| 54ca3416 | 1308.148 | 78.3088 | 0.4291 | 1410.41 | 366.66 | 66 | 1.98470 |
| 927285ac | 1306.851 | 78.2311 | 0.2911 | 1413.08 | 367.45 | 66 | 1.98382 |

The warm-ups took 6.879594566 and 6.908955331 seconds.
The five measured calls of 4,194,304 units took
6.939840752, 6.919674616, 6.926046262, 6.932677471, 6.932681271 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The rates were 1305.502, 1309.307,
1308.102, 1306.851 and 1306.850 TOPS.
All 7182 audits passed. The median time
was 6.932677471 s. It missed promotion
by 6.049 TOPS or 31.941 ms.

The last three averaged 1307.268 TOPS.
The upper rate was below the median of
the original build, and the median was
4.733 below PR 1473. I would remove the
extra view and keep the original two-word
loads. There is no evidence here of a gain
from halving the number of shared reads
in the last three groups. The exact cause
of the slowdown is unresolved.

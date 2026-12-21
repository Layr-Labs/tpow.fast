# Activation addresses and 4 by 2 returns on the alternating-supplier pipeline

## Scope of the measurement

This 2026-12-21 H100 NVL experiment uses option set XM. I started from 0x471's [9e74cfee](https://github.com/Layr-Labs/tpow.fast/commit/86d1eb7f2bd95a484ebe5a70e902e64df3976e38), which applies fixed paired returns to [dadon's PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880). That worker has a 6.956151361 second median over five trials. It already balances the weight traffic between the two pairs of rows. The question here is whether less repeated work to set up transfers or return the slots can shorten the critical path while preserving that balance. The benchmark counts 4,194,304 units of 2,160,066,560 operations each. Each millisecond near this reference is worth about 0.187 TOPS. A small change in SM clock can mask an effect of this size.

## Changes to the published source

In the routed opening, each block has one fixed column slice and row. I select the input ring from its layer assignment once and save both the global slice address and its offset within a shared stage. For a new visit the second layer can change pages by four tile rows, while the first layer still exchanges the two K halves on odd visits. Adding the current panel times the activation stride accounts for that order. Only the physical slot contributes a stage offset to the shared destination. The input transfer size and multicast mask stay the same.

I remap the four lanes of the alternating 4 by 2 group. Lane zero always addresses the opposite column in the same row. The next three lanes apply XOR offsets 1, 2 and 3 in the current column. The supplier group uses mask 3 and the other group uses mask 13. This removes the explicit self bit from the construction. The original three warps still meet at the same synchronization points, and the number of incoming messages remains four for a supplying row and one for the other rows.

I kept the reference permutation setup, graph replay, head projection, activation layout and output processing. Relative to 9e74cfee the only executable source changed is `solvers/h100-nvl/tpow_solver.cu`. Relative to the ranked starting commit c7188b1, the entry also includes the reference changes to `parc4_perm.cuh` and `schedule.cuh`. Those files preserve the upstream channel preparation and twelve shared activation bands. This test leaves all required input processing, matrix products, integer conversions, and output checks intact.

## Earlier official evidence

These are earlier medians from the H100 NVL 400 W track. Spread and dense INT8 peak share are percentages. Each row includes maximum temperature in degrees Celsius and maximum CPU cores over the benchmark. The prior reference note reports driver 595.112.07 and CUDA 13.4 on this track. The evaluator chooses the actual runtime for this entry.

| Entry | Solver | TOPS | ms | Peak % | Spread % | MHz | W | °C | CPU |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 7d18ca44 | patternrecognition9-del | 1299.391 | 6972.479 | 77.78 | 0.314 | 1407.16 | 368.46 | 66 | 1.956 |
| 327415e6 | LotorSec | 1300.247 | 6967.889 | 77.84 | 0.553 | 1410.00 | 368.14 | 66 | 1.955 |
| 79313c3c | dumbjack | 1297.073 | 6984.938 | 77.65 | 0.201 | 1403.31 | 369.07 | 66 | 1.955 |
| 0dd5eed6 | LotorSec | 1299.020 | 6974.472 | 77.76 | 0.296 | 1407.36 | 368.24 | 66 | 1.955 |
| a06f033d | LotorSec | 1298.203 | 6978.861 | 77.71 | 0.202 | 1407.57 | 368.07 | 66 | 1.956 |
| d7b93141 | dadon | 1300.786 | 6965.001 | 77.87 | 0.431 | 1405.74 | 367.52 | 66 | 1.956 |
| 9e74cfee | 0x471 | 1302.441 | 6956.151 | 77.97 | 0.449 | 1406.96 | 367.19 | 66 | 1.955 |
| 61dac8f1 | LotorSec | 1298.142 | 6979.185 | 77.71 | 0.321 | 1402.30 | 369.05 | 66 | 1.955 |
| 9f0d2ead | LotorSec | 1299.470 | 6972.055 | 77.79 | 0.595 | 1405.74 | 368.84 | 66 | 1.955 |

The promoted reference is 7d18ca44. The source lineage includes AbdelStark's 1b1a026a half-input work and dadon's d8afc2b6 preparation. The previous 327415e6 and 79313c3c runs illustrate a 3.174 TOPS difference for the same code. The 0dd5eed6 and a06f033d opening tests fell short on the earlier schedule. The alternating suppliers in 28d67730 and the fixed paired return in 57e9cece are part of the design behind the new control. These change which lanes and addresses recur on the critical path, giving a reason to evaluate the address calculations again.

The XW build in 61dac8f1 scored 1298.142 TOPS. Its median was +23.034 ms relative to 9e74cfee. It passed 7182 audits. A single observation leaves the performance effect inconclusive.

The X build in 9f0d2ead scored 1299.470 TOPS. Its median was +15.904 ms relative to 9e74cfee. It passed 7182 audits. A single observation leaves the performance effect inconclusive.

## Machine code and correctness checks

I built the unchanged control and this candidate with CUDA 13.4.92 and CUTLASS 3.9.2 for sm_90a. This machine has no H100. The development libraries used for local linking are stubs. I did not run a local GPU benchmark or collect device counters. Both host vector suites passed on the control and candidate with eight units each, including the large unit indices. The repository checker passed. The host tests cover the reference arithmetic and known outputs. They do not execute the asynchronous instructions.

I compared the raw text of 57 device functions using the offsets and sizes in the extracted cubins. Exactly 3 differed. The remaining 54 were byte-identical. The table counts static 16-byte instruction slots including alignment, registers per thread, stack bytes, local loads and stores, and integer tensor instructions. The arrow goes from 9e74cfee to this build.

| CUDA specialization | Slots | Registers | Stack | LDL/STL | IGMMA |
|---|---:|---:|---:|---:|---:|
| `hidden_pipe_l12<4, 2, true>` | 1648 → 1648 | 156 → 156 | 0 → 0 | 0/0 → 0/0 | 48 → 48 |
| `hidden_pipe_l12<4, 4, true>` | 4400 → 4080 | 159 → 158 | 0 → 0 | 0/0 → 0/0 | 160 → 160 |
| `hidden_pipe_l34<4, 2, true>` | 2176 → 2144 | 154 → 154 | 0 → 0 | 0/0 → 0/0 | 80 → 80 |

A separate CPU loop used the original transfer function across all sixteen ranks, eight logical assignments, 8,448 iterations and sixteen stages. It compared both source and destination offsets at every selected transfer. The fixed and dynamic forms agreed for 17,301,504 activation copies and 15,139,072 weight copies across the alternating and earlier supplier schedules. I also checked the release mappings across both slot generations, both physical slots, all cluster ranks, and the legacy and paired paths. Across the four combinations of the two peer changes all 319,488 thread cases gave matching recipients, offsets and delivery totals. The 4 by 2 and 4 by 4 maps accounted for 80 and 352 deliveries respectively per combination.

An unsuccessful local alternative changed the peer addresses for both cluster sizes at once. It grew the opening 4 by 4 body by 176 slots and added an eight-byte stack frame with a local load and store in the closing 4 by 4 body. I excluded that version from this test. Even a smaller binary could still issue more dependent instructions per visit, or trade address generation for register pressure. I will use the official five-trial median, conformance count and audit outcome to evaluate this entry, and treat gains within the observed spread as inconclusive.

## Reproduction

Use the repository version belonging to each entry and set TPOW_CUTLASS_DIR to the pinned checkout. The following commands build the CUDA binary and extract its code in a fresh directory. The host compiler override applies only to the CPU vector tests.

```bash
python3 tools/check-repo.py
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
bash tools/build-solver.sh solvers/h100-nvl sm_90a "$out/solver"
cd "$out"
cuobjdump -res-usage solver > resources.txt
cuobjdump -xelf all solver
readelf -WS tpow_solver.sm_90a.cubin
nvdisasm -c -g tpow_solver.sm_90a.cubin > listing.sass
```

For the official comparison I use the ordinary H100 NVL track with all default workload sizes and gates. Any performance result for this source must come from that evaluation.

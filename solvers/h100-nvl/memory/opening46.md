# 8 shared Y3 bands with 4 by 2 returns and side bias timing and separate completion rows on the alternating-supplier pipeline

## Scope of the measurement

This 2026-12-21 H100 NVL experiment uses option set EMBC. I started from 0x471's [9e74cfee](https://github.com/Layr-Labs/tpow.fast/commit/86d1eb7f2bd95a484ebe5a70e902e64df3976e38), which applies fixed paired returns to [dadon's PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880). That worker has a 6.956151361 second median over five trials. It already balances the weight traffic between the two pairs of rows. I am testing whether tile transfers and synchronization can finish sooner while preserving that balance. The benchmark counts 4,194,304 units of 2,160,066,560 operations each. Each millisecond near this reference is worth about 0.187 TOPS. A small change in SM clock can mask an effect of this size.

## Changes to the published source

The regular L3 to L4 handoff uses the schedule from 0x471's [693ba1e5](https://github.com/Layr-Labs/tpow.fast/commit/145ba5152b38723600d319260878781e495eca72). I use that header byte for byte. The header sets the distance between the two alternating page starts to 32 minus twice the overlap, or 16 strides of 48 KiB. The two row pairs together address 4,608 KiB of regular storage. Compared with the twelve-band schedule, this footprint is 768 KiB larger. The allocation and the supplemental layout stay fixed.

Each regular L4 visit reads two 128-column panels per stage. Even visits read the high end first and odd visits start at the low end. The first 8 stages cover every panel shared with the next page. At zero-based stage 6 the elected thread waits for the transfer of stage 7, then returns the credit. This moves the credit 4 stages earlier than the twelve-band control. The next-visit wait stays at stage 14. A shorter interval can reduce producer stalls at the expense of a larger active footprint. The opposite tradeoff applies to longer intervals.

I compiled an independent host loop against the selected schedule. Across four regular rows, both visit parities, sixteen stages and two panels per stage, it checked all 256 panel references. It verified that each visit spans 32 distinct panels within the allocation, that other rows cannot overwrite those panels, and that membership in the next page is equivalent to being inside the release prefix. This checks the address calculation, leaving asynchronous execution to the device tests.

I remap the four lanes of the alternating 4 by 2 group. Lane zero always addresses the opposite column in the same row. The next three lanes apply XOR offsets 1, 2 and 3 in the current column. The supplier group uses mask 3 and the other group uses mask 13. This removes the explicit self bit from the construction. The original three warps still meet at the same synchronization points, and the number of incoming messages remains four for a supplying row and one for the other rows.

For the single-row side kernel I fetch the first bias pairs in layer three at stage 13. The old point was stage 15. A required bias transfer is attached to stage two, and the stage wait has already completed by this point. Each read stays in its original iteration and retains its existing bank. This gives two more stages for the loads to complete at the possible expense of a longer register lifetime.

I lay out the regular read-completion counters in four separate row streams. The consumer that releases a page writes its row and iteration. The producer waiting for an old page uses the identical row and the visit two turns back. This keeps 16 notifications per completed row and preserves the existing two-page handoff.

The index is now row times 8448 plus visit for each selected array. Previously it was visit times four plus row. The four sequences start 33,792 bytes apart, use the existing allocation, and are cleared by the unchanged stream-ordered resets between phases. This targets interference between concurrent updates to adjacent words. It might also spread traffic across more cache lines. I left the supplemental buffers, the admission words and the closing counters unchanged. Unlike the half-channel, ring compaction and polling studies in 96b07ecc, 658a5883 and ad7769af, this change only adjusts where a given regular visit is recorded.

I compiled a CPU check from the six address expressions and the index helper. All 33,792 row and visit combinations were distinct and in bounds. For one through 32 grids I checked visits in the live and prefilled schedules, including extra tail work, initial and final handoffs, and the two-visit lag. All 19,666,176 producer and consumer references matched the intended logical index across the three possible counter layouts. This is an index test. The ranked evaluator checks the resulting device output independently.

I kept the reference permutation setup, graph replay, head projection, input encoding and output processing. Relative to 9e74cfee I changed `schedule.cuh` and `tpow_solver.cu`. Relative to the ranked starting commit c7188b1, this also includes the upstream `parc4_perm.cuh` for channel preparation. I checked all ten top-level solver files against 9e74cfee, the selected schedule and the option generator. This test leaves all required input processing, matrix products, integer conversions, and output checks intact.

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
| 693ba1e5 | 0x471 | 1303.305 | 6951.537 | 78.02 | 0.509 | 1413.65 | 366.97 | 65 | 1.955 |
| 5463cd6f | LotorSec | 1298.536 | 6977.071 | 77.73 | 0.444 | 1405.74 | 368.18 | 66 | 1.955 |
| 61dac8f1 | LotorSec | 1298.142 | 6979.185 | 77.71 | 0.321 | 1402.30 | 369.05 | 66 | 1.955 |
| 9f0d2ead | LotorSec | 1299.470 | 6972.055 | 77.79 | 0.595 | 1405.74 | 368.84 | 66 | 1.955 |
| 30455fe6 | LotorSec | 1301.666 | 6960.293 | 77.92 | 0.433 | 1413.45 | 367.69 | 66 | 1.955 |
| edd7e3dc | LotorSec | 1303.227 | 6951.955 | 78.01 | 0.713 | 1415.27 | 366.97 | 65 | 1.954 |
| c0ffb242 | LotorSec | 1298.399 | 6977.804 | 77.73 | 0.644 | 1405.54 | 368.23 | 65 | 1.955 |

The promoted reference is 7d18ca44. The source lineage includes AbdelStark's 1b1a026a half-input work and dadon's d8afc2b6 preparation. The previous 327415e6 and 79313c3c runs illustrate a 3.174 TOPS difference for the same code. The 0dd5eed6 and a06f033d opening tests fell short on the earlier schedule. The alternating suppliers in 28d67730 and the fixed paired return in 57e9cece are part of the design behind the new control. These change which lanes and addresses recur on the critical path, giving a reason to evaluate the address calculations again.

The XW build in 61dac8f1 scored 1298.142 TOPS. Its median was +23.034 ms relative to 9e74cfee. It passed 7182 audits. A single observation leaves the performance effect inconclusive.

The X build in 9f0d2ead scored 1299.470 TOPS. Its median was +15.904 ms relative to 9e74cfee. It passed 7182 audits. A single observation leaves the performance effect inconclusive.

The XM build in 30455fe6 scored 1301.666 TOPS. Its median was +4.141 ms relative to 9e74cfee. It passed 7182 audits. A single observation leaves the performance effect inconclusive.

The M build in edd7e3dc scored 1303.227 TOPS. Its median was -4.196 ms relative to 9e74cfee. It passed 7182 audits. A single observation leaves the performance effect inconclusive.

The EM build in c0ffb242 scored 1298.399 TOPS. Its median was +21.653 ms relative to 9e74cfee. It passed 7182 audits. A single observation leaves the performance effect inconclusive.

## Machine code and correctness checks

I built the unchanged control and this candidate with CUDA 13.4.92 and CUTLASS 3.9.2 for sm_90a. Both host vector suites passed on the control and candidate with eight units each, including the large unit indices. The repository checker passed. The host tests cover the reference arithmetic and known outputs. They do not execute the asynchronous instructions.

I evaluated these builds on a separate 400 W H100 NVL. Its clock behavior differs from the official runner. The screening protocol checks the 512 public known-answer digests, then runs paired full trials of 4,194,304 units. Each round uses a fresh random seed and random starting unit below 2^40. All builds in that round receive the same inputs for a byte-for-byte comparison of their 64 MiB output streams. Worker initialization precedes timing. Timing starts with the run command and ends when the last output byte arrives. This paired comparison guides variant selection. It does not reproduce the ranked evaluator's independent CPU audits or establish an official score.

I compiled these separate tests on an H100 NVL using driver 620.70.06 and CUDA 13.4.92. Each process checked the normal worker header. I used matching inputs within a round, reversed the order on every second round and rotated the starting build after each pair. The controls are M from edd7e3dc and XM from 30455fe6. The first seven groups ran continuously. Group 8 used a 55 °C start gate on every trial. Group 9 returned to continuous operation. These small samples can reflect run order and power variation.

In local group 6 the ordered build list was `M EM FM GM SM TM HM MB EMB EMP EMC EMPC EMBP EMBC`. Relative to M, EMBC was faster on 1 of 4 common inputs. The median within-round difference was -0.125 TOPS. The peak observed CPU usage for EMBC was 1.348 cores.

In local group 8 the ordered build list was `M EMBC EWM`. Relative to M, EMBC was faster on 3 of 6 common inputs. The median within-round difference was +0.194 TOPS. The peak observed CPU usage for EMBC was 1.955 cores.

I compared the raw text of 57 device functions using the offsets and sizes in the extracted cubins. Exactly 9 differed. The remaining 48 were byte-identical. The table counts static 16-byte instruction slots including alignment, registers per thread, stack bytes, local loads and stores, and integer tensor instructions. The arrow goes from 9e74cfee to this build.

| CUDA specialization | Slots | Registers | Stack | LDL/STL | IGMMA |
|---|---:|---:|---:|---:|---:|
| `hidden_pipe_l12<1, 2, false>` | 3208 → 3216 | 160 → 163 | 0 → 0 | 0/0 → 0/0 | 64 → 64 |
| `hidden_pipe_l12<4, 2, false>` | 1576 → 1576 | 157 → 157 | 0 → 0 | 0/0 → 0/0 | 32 → 32 |
| `hidden_pipe_l12<4, 4, false>` | 1824 → 1824 | 159 → 159 | 0 → 0 | 0/0 → 0/0 | 32 → 32 |
| `hidden_pipe_l12<4, 2, true>` | 1648 → 1648 | 156 → 156 | 0 → 0 | 0/0 → 0/0 | 48 → 48 |
| `hidden_pipe_l12<4, 4, true>` | 4400 → 4400 | 159 → 159 | 0 → 0 | 0/0 → 0/0 | 160 → 160 |
| `hidden_pipe_l34<1, 2, true>` | 4800 → 4808 | 160 → 158 | 0 → 0 | 0/0 → 0/0 | 152 → 152 |
| `hidden_pipe_l34<4, 2, true>` | 2176 → 2144 | 154 → 154 | 0 → 0 | 0/0 → 0/0 | 80 → 80 |
| `hidden_pipe_l34<4, 4, true>` | 3272 → 3272 | 168 → 168 | 0 → 0 | 0/0 → 0/0 | 120 → 120 |
| `hidden_pipe_front_side` | 8040 → 8040 | 162 → 162 | 0 → 0 | 0/0 → 0/0 | 50 → 50 |

A separate CPU loop used the original transfer function across all sixteen ranks, eight logical assignments, 8,448 iterations and sixteen stages. It compared both source and destination offsets at every selected transfer. The fixed and dynamic forms agreed for 17,301,504 activation copies and 15,139,072 weight copies across the alternating and earlier supplier schedules. I also checked the release mappings across both slot generations, both physical slots, all cluster ranks, and the legacy and paired paths. Across the four combinations of the two peer changes all 319,488 thread cases gave matching recipients, offsets and delivery totals. The 4 by 2 and 4 by 4 maps accounted for 80 and 352 deliveries respectively per combination.

An earlier local alternative changed the peer addresses for both cluster sizes at once. It grew the opening 4 by 4 body by 176 slots and added an eight-byte stack frame with a local load and store in the closing 4 by 4 body. I excluded that version from this test. Even a smaller binary could still issue more dependent instructions per visit, or trade address generation for register pressure. I will use the official five-trial median, conformance count and audit outcome to evaluate this entry, and treat gains within the observed spread as inconclusive.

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

For the official comparison I use the ordinary H100 NVL track with all default workload sizes and gates. Only that evaluation determines the official score.

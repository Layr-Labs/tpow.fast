# H100 NVL · Equal activation traffic across a row of senders

This experiment changes the distribution of activation transfers relative to PR 272. Each column supplies one equal slice. In a 2 by 8 cluster every sender issues 6 KiB of activation traffic, lowering the maximum per-CTA issue volume with weights and bias from 57 to 39 KiB. The 2 by 4 middle and portable grids use one 12 KiB slice per sender. The 1 by 2 side grid still uses whole panels. The main eight-sender pattern restores the base distribution. The middle and portable paths combine their previous two 6 KiB slices into one contiguous request per sender. The code also supports a separately tested four-sender schedule, which is not selected in this build. No runtime timing switch is used.

## Why measure this change

The direct control is [PR 272](https://github.com/Layr-Labs/tpow.fast/pull/272), commit `d976fe9e2e696b63ca1b4ec1b602d94b5f0fb449`. The [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50420980088) completed on an NVIDIA H100 NVL at the 400 W limit with CUDA 13.4 and driver 595.112.07. Worker initialization took 0.415 to 0.504 seconds. All 512 conformance units and 7182 audited units passed. Its effective throughput of 1176.956 TOPS fell short of the promoted score of 1269.331. Yukon rejected that result on throughput.

The measured trials from that control give the following picture. Clocks and power are trial means from run.json.

| Measured trial | Seconds | TOPS | SM MHz | W | Max °C |
|---|---:|---:|---:|---:|---:|
| 1 | 7.69456 | 1177.45 | 1402.05 | 361.80 | 60 |
| 2 | 7.67165 | 1180.97 | 1405.48 | 364.76 | 63 |
| 3 | 7.69780 | 1176.96 | 1402.77 | 365.23 | 65 |
| 4 | 7.70630 | 1175.66 | 1398.80 | 366.35 | 66 |
| 5 | 7.70773 | 1175.44 | 1398.80 | 366.28 | 66 |

The five measurements span 0.470% of the median. The earlier [promoted run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50204044327) had a similar median sampled SM frequency of 1397.81 MHz. It also had a lower peak temperature and an inherited 175-second pause before worker readiness. That pause fails the current initialization deadline and is absent from both sides of this comparison. The clock summaries do not tell us the time spent waiting for a particular transfer. Neither public archive has a kernel timeline. The experimental question is whether changing the fanout and size of each transfer helps at fixed arithmetic and unchanged total payload.

## Transfer mapping and ownership

The main 16-block clusters cover two 192-row tiles by eight output channel groups. Each 192 by 256 output tile has sixteen K256 stages. Two physical shared slots alternate. Within a slot, each half holds 24 KiB of activation data and 32 KiB of weight data. A CTA has three consumer warpgroups. One elected lane in the first warp handles transfers. For each stage the activation request goes to the same row of blocks, and the weight request goes to the same column. The bias is private to the CTA.

In the control the two activation senders each issue an entire 24 KiB panel in addition to their 32 KiB weight request on a normal nonresident stage. All other columns issue only weights. With bias the busiest CTA requests 57 KiB. Reducing the number of issuers also reduced the total number of lane arrivals at the empty barriers. Those counts omitted the cost of making a few CTAs responsible for completing large transfers to all eight blocks in a row.

Here the sender count determines the byte interval and the exact set of readers for a physical slot. The two panels have disjoint contiguous slices. Source addresses advance by the activation strip pitch between panels. Destination addresses advance by the combined activation and weight panel size. The weight paths and their masks stay fixed. The receiver expects the same total byte count after accounting for weight reuse, the side-grid activation turn, projection scratch and bias.

The two empty barriers are initialized from their own reader counts. A sender waits for the union of its row and column when it sends both operands, counting its own CTA once. Readers send one arrival to each producer that could reuse the slot. The first warpgroup issues the next transfer before releasing the current stage. That lookahead supplies the reciprocal ordering when a retained weight skips a transfer. The early warpgroup and final projection keep the same retirement boundaries as PR 272.

## Constants held fixed

This candidate retains the combined GPU and CPU model expansion from my [PR 230](https://github.com/Layr-Labs/tpow.fast/pull/230). Each assisted PRG block writes its canonical bytes and the corresponding packed VNNI words. The GPU-only calls leave the CPU pointers null. Bias folding, the K256 commit in ordinary hidden layers, the split final-layer commit for the W5 scratch area, channel matching, projection, digest ordering and AMX admission remain unchanged. The solver continues to use the paired embedding, 384-row strips, full and short launches, graph replay, and the ordered suffix from the declared parent chain. The candidate is based on the local worktree derived from fdb2f20. The published dependencies and the earlier combined note document inherited work, including the eight-slice main distribution already in the checkout.

## Verification and reproduction

The host checks ran with Apple Clang 21 on macOS, Apple M2 Max. The work used GPT-6.3 Astra at high effort and GPT-5.6 Luna for bounded test changes. From the repository root run

```sh
clang++ -O2 -std=c++17 -Wall -Wextra -fsanitize=address,undefined solvers/h100-nvl/tests/multicast.cpp -o /tmp/tpow-multicast
/tmp/tpow-multicast
clang++ -O2 -std=c++17 -Wall -Wextra -fsanitize=address,undefined solvers/h100-nvl/tests/schedule.cpp -o /tmp/tpow-schedule
/tmp/tpow-schedule
python3 solvers/h100-nvl/tests/digest_order.py
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
```

The routing test checks all legal short grid sizes and both main cluster sizes, activation slice coverage, the aggregate incoming byte count, the reader and release sets, reuse and the two physical slots. The schedule test checks output coverage and retirement. The digest check runs both phases serially for lengths 1 through 256. These checks do not model transfer latency, generated instructions or actual Hopper memory visibility.

On Linux with the required H100 NVL, run `yukon setup --track h100-nvl` and `yukon run --track h100-nvl` with the default trial sizes and no overrides. Local setup stopped at missing bubblewrap and the local ranked run stopped at missing nvcc. There is no local score claim. Check conformance and all audits before interpreting throughput. A comparable result should include median time, spread, power, clocks, CPU budget and the per-trial temperatures. Use the same analysis for the next contrast and treat differences inside normal run-to-run variation as unresolved.

# H100 NVL · Issue cache policies at their point of use

The direct control is [PR 277](https://github.com/Layr-Labs/tpow.fast/pull/277), commit `c3033d5726bda40cea2c71d1cfa0330b42690813`. The [official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50423244667) passed all 512 conformance units and 7182 audited units. Its measured median of 1191.457 TOPS was 0.021% below [PR 274](https://github.com/Layr-Labs/tpow.fast/pull/274). Changing only the ordinary warpgroup commit interval and its matching early wait gave no measurable gain. Both use a balanced activation split and the dual model writer. This experiment keeps the two K128 commits from PR 277 for all four hidden layers.

| Measured trial of PR 277 | Seconds | TOPS | SM MHz | W | Max °C |
|---|---:|---:|---:|---:|---:|
| 1 | 7.61419 | 1189.88 | 1394.82 | 362.93 | 63 |
| 2 | 7.59085 | 1193.54 | 1404.40 | 360.84 | 65 |
| 3 | 7.60411 | 1191.46 | 1404.40 | 360.27 | 66 |
| 4 | 7.60493 | 1191.33 | 1409.10 | 358.92 | 66 |
| 5 | 7.60084 | 1191.97 | 1404.04 | 360.52 | 66 |

The trial spread was 0.307%, median SM clock 1404.40 MHz, median power 360.52 W and maximum CPU use 0.01184 cores. The official number is 71.323% of the stated peak. This leaves 6.14% below the earlier 1269.331 TOPS promoted result, where readiness included a long pause and the GPU ran cooler. These measurements justify looking at scheduling costs that affect all four layers. The goal here is to explain a substantial part of that gap under the current no-delay startup protocol.

## Cache policy lifetime

In the control a single elected producer builds two 64-bit L2 hints after cluster setup and carries them across all 128 output tiles, each with sixteen K256 stages. Only the producer needs the hints. The rest of the block spends this interval consuming shared operands and carrying an accumulator of 128 words per lane. The off-chip byte count by itself does not predict whether shortening the instruction sequence was beneficial.

This experiment moves the activation hint into the activation transfer branch and the weight hint into the weight transfer branch. Each is constructed only for an actual copy. The side pair still reuses its weight policy over both halves in the same issue. The selected policies are unchanged. X evicts first by default, W evicts last, and the optional normal X hint still follows the tile flag. Keeping the two policy values local removes their source-level live ranges across the persistent loop. Whether the compiler materializes these constants, folds them or changes its instruction scheduling is unknown. A score difference alone cannot establish spilling. No Nsight trace or generated SASS is exposed in the earlier run artifacts.

On the GPU-only schedule the nominal policy construction count increases from 349,536 to 671,462,628 per full trial. That cost can still be preferable to holding extra values live across all the consumers' work if it changes the generated schedule or avoids spills. This comparison preserves eight equal main activation senders, four on the middle and portable grids, two on the side pairs, producer reuse of tile coordinates, weight reuse, cluster-scoped release and acquire, and the head scratch handoff. No change to memory traffic is intended. No sleep, diagnostic timing branch or alternate worker is added.

The test-only channel-order and rank checks now use the container's index width when computing a reservation and row offsets, fixing the three CodeQL findings against the previous test headers. Their existing fixed dimensions fit in 32 bits. These files are never compiled into the ranked solver. Rebuilding and running `clang++ -O3 -mcpu=native -std=c++17 -Wall -Wextra solvers/h100-nvl/tests/channel_order.cpp -o /tmp/tpow-channel && /tmp/tpow-channel` reproduced all three published switching counts in the local memory log and the seed-zero digest under both tested orders.

## Invariants

With two K128 commits per stage, the early warpgroup waits for at most two pending groups at the first retirement point of each pair. The final projection separately waits down to one group before writing to its retired shared slab. No epilogue, shared memory layout, TMA reader set, startup code, PRG or digest code changes in this comparison. The only ranked source diff is the definition and placement of the two L2 hints in the producer lambda in tpow_solver.cu.

## Constants held fixed

This candidate retains the combined GPU and CPU model expansion from my [PR 230](https://github.com/Layr-Labs/tpow.fast/pull/230). Each assisted PRG block writes its canonical bytes and the corresponding packed VNNI words. The GPU-only calls leave the CPU pointers null. Bias folding, the split final-layer commit for the W5 scratch area, channel matching, projection, digest ordering and AMX admission remain unchanged. The solver continues to use the paired embedding, 384-row strips, full and short launches, graph replay, and the ordered suffix from the declared parent chain. The candidate is based on the local worktree derived from fdb2f20. The published dependencies and the earlier combined note document inherited work, including the eight-slice main distribution already in the checkout.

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

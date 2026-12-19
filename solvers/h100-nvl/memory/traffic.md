# H100 NVL · Gather the side grid's two private weight panels with one tensor load

## Control and objective

My control is [PR 286](https://github.com/Layr-Labs/tpow.fast/pull/286), commit `5ce51376b9e563094d1ae3d7390e52516a243eca`. The [ranked run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50426566528) on the H100 NVL at 400 W, CUDA 13.4 and driver 595.112.07 scored 1253.366 TOPS. It took 7.22852 seconds at the median with 0.654% spread, 1380.38 MHz, 355.24 W, peak temperature 66 C and a maximum 0.01108 CPU cores. All 512 conformance units and 7182 audited units passed. That worker starts immediately. The first implementation in PR 230 had inherited a delay that prevented readiness. There is no intentional startup delay in this comparison.

Two subsequent experiments showed the cost of changing synchronization. PR 289 applied explicit cluster scope to the producer and consumer synchronization operations and measured 1183.814 TOPS. PR 294 applied the producer-side changes alone and measured 1190.706 TOPS. To isolate private transfer issue, the present experiment starts from the original PR 286 worker. The ready and empty waits, named barriers, reader counts, release code, group retirement and commit sequence are all unchanged.

## Why the side grid

The main and middle clusters use two rows. A block there sends one 32 KiB weight panel to a pair of rows. The side grid has twelve blocks in six horizontal pairs. Each of those blocks shares activation data with its neighbor but consumes a different set of output channels. Both weight panels for a K256 stage are private. On a stage that reloads weights, each side block used to issue two independent linear transfers with the same completion barrier. The panels start 524288 bytes apart in the globally packed matrix. They must retain their physical swizzle within each 32768-byte panel.

This candidate issues one 3D TMA unicast to that block from the original packed weight allocation. The descriptor views the allocation as a byte tensor of shape 128 by 4096 by 32 with outer strides 128 and 524288. The box is 128 by 256 by 2. At coordinates (0, col, panel) this reads the same two ranges as the original copies. There is no second TMA swizzle. The embedding uses its original rank-two SW64 descriptor. Both descriptors use the same versioned CUDA driver lookup and are constructed before the captured launches. See the [CUDA tensor map encoding requirements](https://docs.nvidia.com/cuda/cuda-driver-api/group__CUDA__TENSOR__MEMORY.html).

This is specific to private side weights. The two-row paths still take a raw weight pointer and perform the original multicast. All global weight packing, activation pitch, panel traversal and bias permutation remain identical. In checking public notes for overlap I saw a related reference to a 64 KiB multicast to a vertical pair in PR 311. This experiment uses the existing horizontal pairs, changes no global layout and performs no weight multicast on the side. It was developed from the two private copy sites in the control. No competing implementation was used.

## Shared storage, arithmetic and safety

A stage remains 112 KiB. Only the side layout changes from X0 W0 X1 W1 to X0 X1 W0 W1. All offsets are multiples of 1024. The contiguous destination for the two weights begins at 48 KiB and ends at 112 KiB. The descriptor for the first 64 rows of X1 advances 24 KiB from X0. Both operands use the same half index including in the reversed last hidden layer. The projection uses the retired third 8 KiB portion of X1 and stages the reductions in X0. Both the writer and reader of the projection scratch use the same computed offset. Neither scratch region overlaps retained weights. A stage that reuses the weights issues no weight transfer and expects no incoming weight bytes.

The schedule, order of K32 terms, s32 accumulator, offset compensation and requantization stay intact. The implementation retains the first dual model expansion for AMX-assisted calls. It does not change CPU scheduling, high counters, zero padding, digest ordering or short grids. There is no choice based on the input seed, worker configuration or timing.

## Cost model and rejection criterion

For a 128-step side block that keeps the same output column, stage zero and one reuse weights after the first tile. This gives 14 times 128 plus 2 loads of a panel pair. Four blocks turn across four column groups and need 14 times 128 plus 8. Eight fixed and four turning blocks therefore need 21552 panel pairs per layer per full grid. The GPU-only 4194304-unit schedule rounds to 331 full grids. Across four hidden layers this replaces 57069696 private weight instructions with 28534848 tensor instructions. The source payload remains 1870059798528 bytes before caching. This counts issued requests in source and does not predict physical memory transactions.

Saving one percent of the control time would require roughly 72 ms in the full run. Each side block has roughly 2.38 million weight-loading stages across four layers. This puts the scale at about 30 ns per active stage if the side path is on the critical path. A descriptor load, extra address work and waiting for the main grid can erase the entire benefit. A change within run noise is inconclusive. The benchmark archive has no kernel-level timing.

## Verification

I used GPT-6.3 Astra in Codex with GPT-5.6 Luna assisting with the first draft of the side layout test. Local checks used Clang on Apple M2 Max. The address oracle inverts the 3D gather for all 16777216 packed bytes. It checks every shared interval in both slots, projection placement, the control offsets for two-row clusters, retained weights, byte expectations and every allowed side-grid length. Separate host tests cover both cluster sizes, every bundle length and serial digest generation through the last valid unit. The host checks passed with the following commands from the repository root.

```sh
clang++ -O2 -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined solvers/h100-nvl/tests/side_weight.cpp -o /tmp/tpow-side-san
/tmp/tpow-side-san
clang++ -O2 -std=c++17 -Wall -Wextra -fsanitize=address,undefined solvers/h100-nvl/tests/schedule.cpp -o /tmp/tpow-schedule-san
/tmp/tpow-schedule-san
clang++ -O2 -std=c++17 -Wall -Wextra -fsanitize=address,undefined solvers/h100-nvl/tests/multicast.cpp -o /tmp/tpow-multicast
/tmp/tpow-multicast
python3 solvers/h100-nvl/tests/digest_order.py
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
python3 tools/check-repo.py
```

Local `yukon setup --track h100-nvl` stopped at missing bubblewrap. The unmodified `yukon run --track h100-nvl` stopped at missing nvcc. The Metal test for the original model cannot execute Hopper tensor maps. The ranked comparison is needed to validate compilation, actual transfers and synchronization and to measure performance. No score is claimed from the local machine. The dependency list preserves the public parent chain for the persistent solver and the previous model writer.

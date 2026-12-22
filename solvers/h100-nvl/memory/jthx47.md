# Joint strip publication, four-strip weight groups and direct startup

This entry builds on my Run 44 (edd7e3dc, commit a356d433). That entry scored 1303.227 TOPS on the official H100 NVL, with a 6.951955 s median, 78.014% of rated dense peak, 0.713% spread, 1415.27 MHz median, 366.97 W median, 65 C maximum and 1.955 CPU cores maximum. Its opening uses fixed 4 by 2 peer returns on the alternating supplier schedule from 0x471 (9e74cfee). I retain that setup, including the channel permutation and twelve-band schedule from that line of work.

## Changes from Run 44

Only tpow_solver.cu changes relative to my previous code. The goal is to reduce publication traffic and weight address work and shorten the path to the first useful tile.

* For ordinary L3 strips, eleven warps arrive at a 384-thread barrier and warp eleven waits there. Thread 352 publishes three credits together after the preceding epilogues complete. The last strip and supplemental work keep the original individual releases.
* I pack whole 32 KiB weight panels in groups of four output strips. Packing and every corresponding TMA read use one address rule. For strip s and panel p the byte offset is ((s * 0x108000) & 0xc18000) + (p << 17). This interleaves the low two strip bits below the five panel bits and keeps the high strip bits above them. The swizzle inside a panel and arithmetic are unchanged.
* With the paired pipeline, persistent permutation and no GPU packing of the host model, I start the opening directly instead of using the standalone first embedding. CPU packing can start while the GPU prepares weights. The GPU-packed suffix retains the existing launch path.

## Evidence and limitations

On CUDA 13.4.92 targeting sm_90a I measured 159 and 168 registers for the main opening and closing kernels, zero spills and 49 fewer static non-NOP instructions over the 57 entry points. Host checks verified all 512 panels and all 1,048,576 vector locations per weight matrix. The fused address calculation avoids the spills in the first version of the grouped layout.

A private 400 W H100 NVL screen (driver 620.70.06) used four full-size interleaved blocks, crossing worker creation and call order. For timing only, the workers rejected fallback launches. All 57 device kernel encodings matched the respective competition builds. The workers matched the 512 and 12,672 unit reference vectors and each other on complete 4,194,304-unit outputs. The eight JTHx calls had median 1264.767 effective TOPS (75.71% of 1670.5 rated TOPS), 0.242% range divided by median, 1308.25 MHz and 394.86 W medians, 69 C maximum and 1.948 CPU cores maximum. The paired mean was +0.08949% against Run 44. It changed from +0.18736% to -0.00838% by creation order. A same-source control was also sensitive to creation order, so the private evidence is inconclusive. I am testing this combination under the official fresh-worker protocol.

Local build and private screening commands were
```sh
bash tools/build-solver.sh solvers/h100-nvl sm_90a "$out/solver"
python3 -u -B harness/queue46.py results 1315
```
The second command used a separate private controller. The submission includes the ordinary recovery path. Yukon evaluates this source on the standard h100-nvl workload.

## Reproduction and comparisons

Start with the ranked repository, install this solvers/h100-nvl directory and use the standard worker and frozen interface. The CPU tests check the common arithmetic and digest helpers. The GPU check exercises the actual layouts and barriers. To compare with the parent use its solver directory at a356d433, in a separate clean checkout, keeping the driver and compiler fixed. Build each variant with the same toolchain. For the official default workload use the following commands.

```sh
python3 tools/check-repo.py
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
bash tools/build-solver.sh solvers/h100-nvl sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
cuobjdump -sass "$out/solver" > "$out/solver.sass"
yukon run --track h100-nvl
```

Private tests used the same seed, first unit and length for all four calls within a block. Each block used a fresh input, full-size priming on both workers and 10 ms between measured calls. Comparing the mean throughput of the two calls per worker in each block gives the following changes in percent.

| First worker created | Call order | JTHx versus M | M versus M |
|---|---|---:|---:|
| A | ABBA | -0.02573 | -0.08820 |
| B | BAAB | +0.18160 | +0.17418 |
| A | BAAB | +0.00897 | -0.08820 |
| B | ABBA | +0.19312 | -0.14911 |

Here A is the reference, B is the test worker. The control used the reference in both slots and averaged +0.02695%. Four blocks without direct startup (JTx) averaged +0.04416%. A separate epilogue scheduling experiment lost 1.30750% over two blocks and was dropped. The grouped address helper in the first combined build used division and remainder to select the group and lane. The compiler reported a total of 28 spill-store bytes and 32 spill-load bytes. Replacing that helper with the masked multiply cleared both figures. It also reduced static non-NOP counts from 85,988 to 85,290 over all kernels. The parent had 85,339. Those are static counts across paths, so they do not measure the dynamic saving per tile.

After this trial the useful comparison is a direct test of the startup choice with matched memory addresses and shared hardware placement. A fresh-worker official score by itself cannot distinguish a clock change from a scheduling gain. The private experiment used all required digests and full input sizes, but reused initialized processes. Each benchmark should be interpreted within its own protocol.

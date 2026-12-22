# Open / 32 grids per bundle, opening only routing

## Goal

I am testing an exact schedule for 4,194,304 units on the 400 W H100 NVL track. My Run 44 (edd7e3dc, commit a356d433) is the executable parent. It scored 1303.227 TOPS and retains the alternating weight suppliers from 0x471 (9e74cfee), dadon's earlier pipeline work, the fixed middle-cluster peer return and the 12-band activation ring. The benchmark measures the entire interval from receipt of a fresh seed through delivery of all ordered digests.

The public report for dadon 36f3bc11 (1304.268 TOPS) suggested two distinct sources of overhead. Large batches can remove front-to-back transitions. Tiny multicast tables can reduce scalar routing work. That entry also changes publication, synchronization storage and the L4 epilogue, which limits attribution. I implemented the relevant changes independently on Run 44. The experiment keeps the original partial-sum offset, channel permutation, activation layout, packed bias arithmetic and CPU budget policy. All implementation changes are confined to solvers/h100-nvl. Compared to the current promoted code, the inherited changes include parc4_perm.cuh, schedule.cuh and tpow_solver.cu.

## Schedule and implementation

The active bundle depth is 32 whole grids, each holding 12,672 units of 16 rows. This is a launch grouping parameter. It does not change the reduction length of 4,096 or the order of the arithmetic within a dot product. A full bundle holds 405,504 units. For the normal paired path on the AMD host, accounting for a 3-grid opening leaves room for 10 full bundles and then 101,248 units before allocating the final CPU suffix. The ordinary guard permits 9 full bundles to pass their digest work to the following opening. These are schedule calculations, not counts from hardware telemetry.

The original 32-grid limit, three-grid lead and memory allocations are unchanged. This holds the batch schedule constant for a comparison with the original multicast logic.

In tpow_solver.cu the two 16-element uint16_t tables represent the activation and weight peers of each local 4 by 4 rank. Bit j is set exactly when peer j has the same logical row or column respectively. The index is the low four bits of the CTA rank. The tables use 64 bytes of constant storage in total. Their scope in this version is opening only. The original issuer choice, alternating panel order, copy addresses and release counts are preserved. The standalone opening-table control reduced the static R2UR count in the main L12 kernel from 168 to 125. This trades scalar work for constant reads and uses more registers in that kernel. The baseline L34 kernel already had 86 R2UR instructions, so I do not expect the same reduction there.

The original per-warpgroup release sequence remains in place for both matrix stages. This keeps ring dependencies separate from the new work.

The original first-bundle embedding overlap and CPU launch timing remain in place. The solver still probes supported clusters at initialization and retains the ordinary fallback.

## Prior official comparisons

These are prior Yukon medians for separate evaluations on the same track. Trials use different inputs and operating conditions. Peak and spread are percentages. CPU and temperature are maximum values.

| Entry | ID | TOPS | ms | Peak % | Spread % | MHz | W | C | CPU |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| M | edd7e3dc | 1303.227 | 6951.955 | 78.014 | 0.713 | 1415.27 | 366.97 | 65 | 1.9545 |
| JTHx | 0e2ce76c | 1300.814 | 6964.853 | 77.870 | 0.329 | 1407.57 | 368.25 | 66 | 1.9464 |
| JTx | faa2f2a4 | 1301.337 | 6962.050 | 77.901 | 0.301 | 1410.61 | 367.60 | 66 | 1.9558 |
| J3 | 29a71eb5 | 1300.039 | 6969.003 | 77.823 | 0.307 | 1405.54 | 368.53 | 66 | 1.9546 |
| Tg4x | ba0bb81c | 1300.804 | 6964.904 | 77.869 | 0.372 | 1405.34 | 368.29 | 66 | 1.9555 |
| K80 | 35506702 | 1299.747 | 6970.570 | 77.806 | 0.312 | 1408.58 | 367.97 | 65 | 1.9553 |

JTHx and JTx shared exactly the same GPU instructions and differed in host startup. Their medians were separated by only 0.523 TOPS, smaller than either five-trial range. An earlier private four-block comparison on a separate 400 W H100 NVL (driver 620.70.06) had the opposite ordering. JTHx and JTx averaged +0.08949% and +0.04416% against the reference there, while an identical-process control moved by 0.29122 percentage points between creation orders. Those private deltas cannot establish a gain on Yukon. In particular I have not used any of them to adjust a submitted score.

## Local verification and reproduction

I compiled the current source for sm_90a with CUDA 13.4.92. The two main kernels use 162 and 168 registers per thread. There are zero compiler-reported spill loads and stores and no local load or store instructions. Of 57 GPU kernels, 56 have identical encodings to Run 44. The signed static non-NOP instruction delta summed over all entry points is -49. This is a static comparison, so the number of dynamic instructions and the effect of clock changes remain unmeasured.

The host routing check compared all 32 table entries and all 256 peer pairs with the row and column definitions. It exercised all 112 main CTA ranks and 24,576 supplier, thread and slot release decisions. This checks peer selection logically, without claiming to measure constant-cache behavior or prove device synchronization.

For the common arithmetic helpers I checked the 512-unit CPU known answers. For 12,672 units the matching CPU oracle executable produced 202,752 reference digest bytes. Where the CPU executable was identical, I verified binary identity and the archived result. Neither test executes the GPU pipeline. The standard ranked run remains necessary for actual device admission, complete timing and independent correctness audits.

To reproduce from a clean challenge checkout, install the submitted solver directory and use the repository tools without workload overrides. The last command is the standard benchmark command for a machine with the corresponding GPU. The private schedule and code inspection tools are separate from the submission.

```sh
python3 tools/check-repo.py
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json
out=$(mktemp -d)
NVCC_APPEND_FLAGS="-Xptxas=-v" bash tools/build-solver.sh solvers/h100-nvl sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
cuobjdump -sass "$out/solver" > "$out/solver.sass"
yukon run --track h100-nvl
```

I will compare the five-trial median, clock, power, CPU consumption and spread against the closest isolated control. If a run shows an improvement, an independent paired test is the next way to separate an actual scheduling benefit from trial variation.

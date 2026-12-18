# Exact unsigned and grouped weight encodings

These are development experiments from 2026-12-18, starting at `8736798`. None of the following kernels was enabled in the ranked worker. The CPU tests used a Ryzen 7 3700X. The device replay used CUDA 12.8.93, driver 580.178.04 and a GeForce GTX 1070 Ti. The Hopper build used CUDA 13.4.92, CuTe 3.9.2, `sm_90a`, and the repository build script. The GPU replay checks arithmetic with DP4A. It cannot run Hopper's WGMMA, multicast or shared-memory network. There are no local H100 throughput, clock, spread or power measurements.

## Alternating columns

The earlier [sparse and group-shift test](ptx-cache.md) used the first hidden matrix. I extended the group search to the actual packed weights and activations of [both test seeds](block-compression.md). Each group contains G consecutive output columns in the physical order seen by WGMMA. For every input position k, choose one signed byte d[k] and a fixed mask s[j] on the output columns. Store w'[j,k] = w[j,k] + s[j] d[k]. For each input row the correction is a single dot product with d, subtracted from the masked columns before q. I restricted d to the intersection of all valid byte intervals. The reference check compared the recovered integer and the full 32-bit multiply and bias.

The objective counts XOR bit changes within each consecutive quartet, with edge weights 64, 54 and 64 from the adjacent-column experiments in [7e634061](https://github.com/Layr-Labs/tpow.fast/pull/57) and [the ordering tests](hopper-nvl.md). I screened six masks on 256 columns of each layer and ran the alternating zero/one mask over all 67,108,864 weight bytes per seed. The test reconstructed 16,384 sampled dots per seed at each width. The last column counts extra scalar products when every group gets its own dense correction. It excludes any rounding up of tensor instruction widths.

| G | Fewer weighted bit changes, ascending seed | Fewer weighted bit changes, second seed | Extra products |
|---:|---:|---:|---:|
| 16 | 17.7796% | 17.7768% | 6.2500% |
| 32 | 10.3069% | 10.3070% | 3.1250% |
| 64 | 5.5849% | 5.5887% | 1.5625% |
| 128 | 2.7329% | 2.7319% | 0.7813% |
| 256 | 1.1314% | 1.1254% | 0.3906% |

I stopped this path. The bit counts are a switching proxy. The correction work, its data movement, and the extra epilogue addition are real. Even the best changes in bit counts do not give enough evidence of a net advantage under the power cap.

## Unsigned operands and row sums inside a cluster

[PR 212](https://github.com/Layr-Labs/tpow.fast/pull/212) and [PR 215](https://github.com/Layr-Labs/tpow.fast/pull/215) motivated a different implementation of the unsigned experiment. For u = x + 128 and v = w + 128, the original signed dot is

~~~
sum(u v) - 128 sum(u) - 128 sum(w).
~~~

The maximum unsigned accumulator is 266,342,400. The row correction fits in 133,693,440. The column term uses signed w and folds into the bias after undoing the old accumulator offset. Flipping bit 31 of each adjusted bias from L0 through L3 produces the increment of 128 in the next activation byte without another pass. L4 retains the signed output expected by the projection. Every full grid can choose the unsigned representation and every partial grid still has the complete signed model.

Instead of writing a separate global row sum when each activation is produced, the N blocks in a cluster row split the 16 K256 stages by stage index modulo N. Each computes just its share of the sum. One version uses an auxiliary 64 × 8 × 32 unsigned WGMMA against bytes of value 128. Another uses shared-memory vector loads and DP4A with four ones. One lane of every four writes two partial sums. Each sender contributes 768 bytes per tile. The prototype uses two local banks and a cluster rendezvous, then reads its peers' contributions through mapped shared addresses. I also compiled early and late `cp.reduce.async.bulk.shared::cluster.shared::cta` alternatives. They need a separately initialized reduction destination and transaction counter. Those two variants received compile checks only.

The full unsigned test binary linked with 85 GPU functions. All 12 new main, middle, side and projection variants used 158–168 registers per thread with zero stack and no spills. The first unrolled versions had spilled. A separate shorter unroll also produced a C7511 serialization warning and was dropped. The tested implementation uses a two-step unroll.

* A CPU check covered 16,896 tiles, 45,888 corrected integer dots and 5,873,664 K32 contributions, including both byte extremes. All three injected faults were detected.
* The launch simulator covered 107,270 requests including every bundle length, the upper endpoint and invalid ranges. It recorded 411,240 recoded grids and 4,934,880 unsigned launches. Short grids stayed signed.
* The DP4A replay matched the six reference layers and all 1,816 digests from three seeds. Omitting a peer contribution failed at L1.
* The first public comparison, PR 212, passed 512 conformance units and 7,182 audits on H100 NVL at 1,257.098 TOPS. Its median was 7.20705393 s with 0.4092% spread, 1,398.15 MHz median SM clock, 352.82 W median power, 47 °C maximum temperature and 1.744 maximum average CPU cores. The run also changed CPU work and launch details. That result cannot isolate the energy cost of unsigned multiplication.
* The second public comparison, PR 215 (575d7db6), passed 512 conformance units and 7,182 audits on H100 NVL at 1,254.059 TOPS (75.071% of dense peak). Its median was 7.224523092 s with 0.1320% spread, 1,398.89 MHz median SM clock, 353.07 W median power, 47 °C maximum temperature and 0.0111 maximum average CPU cores. All five measured trials reported the software power cap. Even with very little host work and a peak temperature of 47 °C it finished 1.20% below the leader. Its separate packed BMMA work, shift correction, weight swizzle and operand changes prevent an isolated attribution. Verified from the public Yukon receipt with `yukon wait` on 2026-12-18.

The unsigned cluster experiment remains inconclusive. The signed implementation is still the control.

## Commands for the external development tests

The probes were kept outside the ranked solver tree. The two data prefixes below are the captured packed inputs from the block compression check. The CUDA reproducer uses the same Rust oracle files as the shared-memory replay. All builds used ordinary release flags. The longer compile timeout was local to the contended development host.

~~~sh
g++ -I solvers/h100-nvl -std=c++17 -O3 -march=native -Wall "$R/perturb/one.cpp" -o "$R/perturb/one"
"$R/perturb/one" 4096 2 496 1 "$R/blocks/data/000102" "$R/blocks/data/95c08e"
"$R/unsigned/correct" "$R/blocks/data/000102" "$R/blocks/data/95c08e"
python3 "$R/unsigned/plug.py" full-a
TPOW_BUILD_TIMEOUT_S=1150 TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$R/unsigned/full-a" sm_90a "$R/unsigned/u8-worker"
python3 "$R/unsigned/full-check.py" full-a
python3 "$R/unsigned/test-batch.py" full-a
bash "$R/unsigned/device/full.sh"
bash "$R/unsigned/audit.sh" probe-red
bash "$R/unsigned/audit.sh" probe-red-late
~~~

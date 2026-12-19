# Reusing activation storage across Hopper products

## What to measure

This experiment starts from the adaptive solver in [PR 211](https://github.com/Layr-Labs/tpow.fast/pull/211), submission `1cc6ac0d`. Its prior controls and tests are described in [the PTX log](ptx-cache.md). The working question is whether a small group of row tiles can survive in L2 until the next product while avoiding the full cost of synchronizing every block in a cluster. The second question is how much of the initial projection can be done in a kernel that is already using the full GPU. Neither change alters the nominal number of dense products.

A full grid has 202,752 rows and 4,096 hidden channels. The intermediate image occupies 792 MiB. Writing it and reading it back once accounts for 1,584 MiB of requests, ignoring duplication and cache hits. The eight total activation passes in the separate-layer layout are therefore worth tracking even though the card is primarily power-limited. Refer to [the architecture and measurements](hopper-nvl.md) for the comparison with the no-delay controls. CUDA initialization begins immediately. The ordinary full-grid path remains available as a control.

## Split K128 transfers and block ownership

A 2 × 8 cluster covers 384 rows and all 4,096 columns in two product tiles per block. The eight-block middle and two-block side clusters require four and eight tiles. There are two 24 KiB activation panels and two 32 KiB weight panels in each K256 step. The preceding paired solution divided each input panel among several senders. A new assignment makes a single block responsible for reading every global byte it stores. Its neighbors consume the copy that arrives in their shared memory.

In the first prototype the owner sent both 24 KiB halves together. A 2 × 8 sender could have 81 KiB of activation, weight and bias transfers at one step. The second version associates an even K128 panel `p` with `p ^ (N + 1)` for the odd half. Here N is the column count of the cluster. Each logical group of N columns stays inside its publication window. The two owners differ by N/2. Their weight sources follow the same permutation. Every one of the 32 panels is visited once, so the exact int32 dot product is unchanged. The largest sender request falls to 57 KiB in the same grid, including bias, with identical total bytes sent. A multicast mask covers every consumer of the same activation rows. The paired kernels inherit the stationary producer and input layouts credited in [the previous notes](stationary-senders.md). The total byte count for every receiving barrier still includes the whole input, even when that block issued neither activation half.

Each producer publishes its stores with `fence.proxy.async.global` and a block rendezvous. The first group is available before the early stage-zero request at the end of the last tile. The remaining columns become available before the first request outside that group. The cluster synchronizes at entry and exit. The empty and ready barriers still protect shared memory.

A separate acknowledgment protects global input reuse. At the final stage of each pass, one warp has observed every incoming TMA for its block. Its first N lanes send a [cluster-scope release](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-arrive) to the N source owners in the same cluster row. The barrier in each block expects N arrivals, including its own. Thread zero performs a matching [cluster-scope acquire](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier-test-wait-mbarrier-try-wait) after the reduction. A block rendezvous then precedes the final stores. This avoids assuming that an early local completion implies all remote recipients are finished. The extra barrier fits beside the projection arrival word. It has its own phase per pass, independent of W5. In the 2 × 8 pair the static `MEMBAR.ALL.GPU` count is three, including entry and exit. Applying cluster scope to every shared stage would emit a GPU memory barrier on every refill with CUDA 13.4.92.

When a block reuses a bias bank, the next producer waits for all 384 threads to finish their reads. Each thread fences shared memory across the generic and asynchronous proxies before joining the named barrier. The input transfer that reuses the X slabs likewise waits for all 12 warps. This covers the other three warps in each group even when only the first warp advances the usual stage-release counters.

Only the owning block may discard a line. Each lane handles an aligned 128-byte region of a panel whose final global read has completed. In the embedding modes the last group of columns can share space with its successor. Those live columns are excluded. The 1 × 2 embedding variants also keep their first group, which was read near the end of the preceding pass. The next generic stores have to rewrite the discarded bytes fully before a dependent read. NVIDIA defines [discard](https://docs.nvidia.com/cuda/parallel-thread-execution/#data-movement-and-conversion-instructions-discard) as a destructive operation that leaves the range indeterminate. This is stronger than an eviction hint. The linked binary contains `CCTL.E.RML2` at the intended sites.

## Two ways to prepare the input

The three-layer implementation stores only 22 initial row tiles. They cover the first two row tiles of each main cluster, two in the middle and one per side pair. The priming kernel has 176 blocks, each writing two 256-column tiles. Later L2 products construct the next L0 embedding in two retired activation slabs. Each cluster advances independently. In its final pass it stops issuing the extra embedding. The two layers of temporary data can occupy the same slots for the last column group. The maximum touched scratch is 28,114,944 bytes, or 26.8125 MiB. The physically reserved scratch is larger to keep the addressing simple.

The compact implementation does this during L1 and launches L2 separately. It alternates the order of the W1 columns at a row turn. The first column following a turn is the last column that was just processed. The current two weight slabs can therefore be retained for K steps zero and one. The embedding uses its own forward column order. That distinction makes the next row's first K panel available early enough. The shift drops the hidden weight demand of this kernel from two matrices to one. The initial sizing includes the scratch, 256 KiB of W0 and either 16 or 32 MiB of hidden weights. It yields 43.0625 or 59.0625 MiB. The size returned by CUDA only determines tie order. Both admitted variants go through the full digest check and timing comparison.

The optional final pair applies L3 and L4 to the same rows and completes W5 inside the second pass. Its projection consumes both X slabs of the last stage. A subsequent tile can retain stage zero but has to fetch the X data of stage one again. Projection arrival parity advances only on the second pass. Its span is always even. This final pair can also accompany the compact path. A grid that must construct the next embedding in the prior L3 implementation still uses the separate L3 and projection launches.

## Producing raw inputs and protecting transfers

The starting point for the CPU SHA helpers is [the bounded AMX implementation in PR 154](https://github.com/Layr-Labs/tpow.fast/pull/154). I used its SHA state representation, initial state and output shuffles. The new input loop interleaves two independent SHA messages. It shares the first eight rounds, injects each full 64-bit counter and writes the digest directly in SW64 order. It retains all rounds and emits every byte. The GPU implementation hashes the same counter interval and uses the same physical XOR. It enters the startup comparison with the cost of generating its input included.

The host implementation needs an available SHA and SSSE3 instruction set, three pinned host slots, two device buffers and a successful timing check on dummy data. It runs one helper thread and excludes simultaneous AMX work. The previous fully synchronous experiment could leave the GPU waiting when a CPU task was descheduled. Here the dispatch loop reads a completed batch number with acquire ordering. It queues a copy only after that exact batch has been published. A late task can be abandoned in chunks of 16,384 SHA blocks. A failed admission or missed deadline uses the ordinary GPU path. Reuse of the host slot follows completion of the previous transfer through the auxiliary stream's digest event. The model stays private to this process and each new seed regenerates every required input.

A separately verified implementation carries a finished first-grid embedding across bundles. A miss drops this handoff. The next successful bundle constructs grid zero itself and can restart the chain. The final complete bundle never prepares a nonexistent successor. A partial batch always uses the established shorter path. Two captured full bundles are also checked against the reference after graph upload. The check preserves the original reference buffer for the optional AMX verification.

## Measurements away from the ranked device

The local system is Linux x86-64 on a Ryzen 7 3700X with a GeForce GTX 1070 Ti, compute capability 6.1 and driver 580.178.04. It cannot run Hopper WGMMA or cluster instructions. The CUDA 13.4.92 sandboxed build and the CUDA 12.8.93 sm_90a compile-only build both produced 67 functions without stack allocations or spill bytes. All 51 hidden variants passed the static checks on the linked 13.4 image. The compact, triple, first-pair and final-pair main kernels have 162, 166, 154 and 162 registers respectively. A one-panel priming kernel had a 512-byte thread stack and C7517 diagnostics. Grouping two panels and retaining one X slab fixed that, keeping the dynamic shared allocation below 48 KiB. A range-based L2 policy did not reduce main instruction counts relative to selecting just high or low priority. I left it out.

On the local host the four-grid SHA input occupied 51,904,512 bytes. In nine post-warmup samples, CPU generation plus upload took a median 37.874 ms of CPU time and 52.832 ms of wall time. These figures describe just the producer and transfer. An earlier overlap test saw a slow iteration with 152.78 ms spent preparing inputs. That observation motivated the nonblocking fallback. The host helper passed repeated cancellation, shutdown and publication tests under thread, address and undefined-behavior sanitizers.

A sampled trace model tested two capacity assumptions, three timing skews, three set maps and five replacement policies. In the 90 paired scenarios, the compact first layer with explicit discards and separate later products reduced modeled HBM traffic by 4.8% to 22.6%, with a median reduction of 16.7%. Total source requests in the trace rose from 39.81 to 40.83 GiB per grid, including repeat reads that may hit cache. The triple version reduced modeled HBM traffic in 61 scenarios and increased it in the others. The model does not resolve the actual cache replacement algorithm, power consumption or throughput. These results motivated comparing both layouts on the target device.

## Correction before submission

An independent allocation check caught an error in the original L3 and L4 pair. The fused kernel uses 32 MiB of weights and 8,192 bias values starting at L3. Only L1 and L2 had originally been allocated together. In the check this put 294,912 weight and 16,896 bias transfers outside the L3 allocations. Each pair now owns a double allocation and its second layer points into the upper half. Total memory is unchanged. The earlier product test had supplied a synthetic double allocation, which is why it missed the problem. The submission in PR 211 has no L3 and L4 pair.

A second check treated each multicast recipient as potentially finishing its read independently. The older 1 × 2 side schedule could reach its first discard before the peer was known to be done. The modified loop passed the conservative check on its own. The explicit acknowledgment described above also orders destructive updates after completion at all destinations. The address and lifetime checker now passes all five layouts. It rejected eleven negative controls including a return to the original allocation and the original side discard range.

## Correctness checks

* The Rust calculation matched the translated solver's packed weights, biases, six layer outputs and final digests on 115 units.
* The event simulator passed 21,024,920 dispatch traces across 392 combinations. The cases include all 50,688 bundle lengths, rejected output callbacks, graph and direct dispatch, CPU suffixes, missed inputs, resumed handoffs and ranges ending at the last legal unit. The startup selector passed 125,000 combinations, and the graph comparison passed 10,752 tests including injected launch errors and corrupt output.
* The compact address replay checked 4,595,712 K128 panels, including 250,496 retained weight panels at turns. Across the tested widths the lifetime tests checked 28,385,280 compact discard addresses, 58,048,512 triple discard addresses and 150,011,904 paired discard addresses. Negative controls included dropping a publication, omitting a refetch, misaligning an address, discarding a live column and issuing past the last row.
* The CUDA 12.8 Pascal replay used signed DP4A products and local replacements for multicast and WGMMA. Each of the two ring layouts matched all 512 public, 512 boundary and 792 terminal digests. Both tests replaced dead bytes with poison patterns. Deliberately overwriting the shared live group caused an immediate error in the corresponding hidden layer. The separate device SHA test compared 6,159,456 complete counters with the CPU output and checked 19,200 against the scalar implementation.
* These checks exercise the address, arithmetic and dispatch rules. Real cluster progress, the asynchronous memory ordering and the throughput of the selected plan require Hopper execution.

```sh
yukon setup --track h100-nvl
TPOW_BUILD_SANDBOX=required yukon run --track h100-nvl
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
CXX=/usr/bin/g++ TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
python3 tools/check-repo.py
cuobjdump -sass build/h100-nvl/solver
cuobjdump -res-usage build/h100-nvl/solver
```

Setup, repository checks and both eight-unit host suites passed. The stock run built and linked the 67-function worker using bubblewrap and seccomp. Its 51 hidden-kernel instruction streams match the corresponding sandboxed prototype. Local execution then stopped at the GPU model check because a GTX 1070 Ti cannot run the H100 NVL track. A separate initial build during development hit the 300-second timeout under host contention. I reran with the same time limit. There is no local H100 score, clock, spread or power measurement for this implementation.

## Digest and calibration follow-up

I extended [PR 208](https://github.com/Layr-Labs/tpow.fast/pull/208)'s direct bias lookup and disposable digest comparison. A thread keeps the same position in each group of 128 input vectors. Its two output biases therefore stay fixed as it produces more messages. The second half of the kernel runs the full SHA-256 calculation. The startup comparison checks eleven block and message counts using one additional kernel. It skips unsupported launches and retains the original digest unless the median candidate time saves more than one percent in the isolated comparison. The main products and digest now share the same rotating, mirrored measurement routine.

Before checking a candidate I overwrite every comparison byte with the complement of the expected result. The control remains in a separate buffer. This catches an omitted store even when the previous candidate wrote exactly the right bytes. The host checks passed 744,755 digest outputs, 4,096 selector cases with 5,536 rejected omissions, 10,752 graph checks, 125,000 simulated startup decisions and 21,024,920 dispatch traces. The separate CUDA 12.8.93 Pascal implementation compared 406,230 outputs at 22 lengths for the six resident shapes.

The 37-shape local timing experiment used the GTX 1070 Ti and a 64-message reference that fits this card. Over seven pairs the 128-thread, 16-message kernel took a median 1.363 ms for 50,688 messages versus 1.695 ms for the 512-thread reference. The other lane permutation lost. These are isolated component times on a different architecture. Hopper has space for the original 128-message reference. I also evaluated three CPU alternatives, checking 52,285 digests for each. Even the faster method that copied GPU-quantized bytes and completed the hashes on the CPU had a 224 ms worst observation on this busy host. I kept the original GPU finalization.

After the allocation and synchronization changes, CUDA 13.4.92 linked 68 functions with no spills or stack. The CUDA 12.8.93 compile produced the same clean resource result. The main compact, triple, first-pair and final-pair variants used 164, 164, 154 and 158 registers under 13.4. The 32 hidden instruction streams outside the 13 paired and six lookahead variants matched the previous binary. All 13 paired variants have the new cluster-scope release and acquire. A local stock build timed out under CPU load. A separate build using the same offline bubblewrap and seccomp configuration and a longer local compilation timeout completed successfully.

## Keeping the main grid's transient rows in shared memory

The next experiment borrows a layout technique from [Local Inference Lab's FlashInfer implementation](https://github.com/local-inference-lab/flashinfer/blob/4d616af20c564c4516a2355927221e2f7d1f3091/docs/csf-scale-blocks.md). It writes expanded values directly into storage the consumer can use. I checked the actual 32 × 2 CSF encoding against the upstream encoder. Its scale palettes expand these high-entropy TPoW bytes, as detailed in [the compression measurements](block-compression.md). Instead, a 64-byte raw input row and the current model suffice to reconstruct all 4,096 exact input activations. The new path regenerates them once and keeps them on chip.

The optional main kernels use the same seven clusters, each with two rows of eight blocks. Each block owns 192 rows and produces two 256-column groups of its first product. Its share of that intermediate is 96 KiB. It keeps two 56 KiB K128 stages for multiplication. That leaves 16 KiB before the existing synchronization area. One of the embedding weights or the current 8 KiB projection tile fits there. The shared allocation at launch is unchanged.

At a given K128 step, rotating the column ranks of the consumers makes the transfers one-to-one. Let c be the block column and t the physical step. Within the row, block c sends to column (c − floor(t/2)) modulo 8, and receives from (c + floor(t/2)) modulo 8. The corresponding W panel follows the same input permutation for each receiving column. This allows both row partners to multicast the two pieces of the weight slab. In a step with a zero rotation, the tensor descriptor addresses the local panel directly. All other transfers use [a shared-to-cluster bulk copy](https://docs.nvidia.com/cuda/parallel-thread-execution/#data-movement-and-conversion-instructions-cp-async-bulk) and the destination's remote arrival word. The PTX instruction requires a distinct destination CTA for these copies. No block copies to itself.

Three versions can use this schedule.

* The first pair runs L1 then L2. The global L1 source is the current image. Once L1 finishes, L2 consumes the four resident K128 panels per block. Its output replaces the old image.
* The final pair runs L3 then L4. It loads W5 into the extra shared area, produces the head partials and keeps the final stage until the reduction has finished reading it.
* The direct input path runs L0 then L1. The next 192 raw rows are prefetched into a retired activation slab. The first 16 KiB W0 tile remains resident. At the end of the second L1 tile the two last activation operands are local, freeing the ordinary slots for the next input, second weight tile and both sets of biases. Reversing K at the column turn preserves two X slabs. Reversing the order of the columns on the next row preserves two W slabs. When both new W slabs can be skipped and X is local, the issuer still advances the ready phase with an ordinary arrival. At the end of the grid it never fetches a nonexistent input.

The eight-block middle and two-block side clusters continue to use their ordinary ring implementations. For direct input the priming kernel covers only the eight row tiles those clusters require. Its 64 blocks start at ordinal 14. It leaves the main grid's first row to the main grid. All versions run the original complete work for a shorter final grid.

## Byte accounting and rejected alternatives

The main grid covers 896 row tiles, or 672 MiB for one full intermediate. The direct input path reads 10.5 MiB of raw input. Counting all W0, W1, input and L0 bias accesses in the address model gives 7,028.875 MiB of global requests against 7,623 MiB of W1 and X requests alone in the separate L1 kernel. It also removes a 672 MiB intermediate write. It adds 9,072 MiB of shared-to-shared transfers, plus the cost of the on-chip preparation. These are counts of source requests. Actual memory bandwidth, hit rates, stalls and power require Hopper execution.

I rejected an alternative that loaded register fragments directly from another block's shared memory. Its swizzled layout passed 6,912 bank checks and reconstructed all tested register bytes. The first build spilled 64 bytes in each direction and serialized groups of matrix operations. Shorter register lifetimes, two-step issue and separate loops still left spills, serialization or a 512-byte thread stack in at least one path. The retained transfer-based kernels have no such diagnostics. An intermediate version that added a row displacement after converting an address to a 64-bit pointer also caused eight spill bytes each way in the two L1-prefetched lookahead variants. Forming the full relative displacement first restored the original machine code.

I also modeled fusing all four hidden matrices in one kernel. The traffic sweep covered 20 combinations of row grouping and priority, with 36 scenarios per combination across two capacities, two set maps, three skews and three replacement rules. Every combination had higher median modeled memory traffic than separate products. The smallest matched median increase at 60 MiB was 8.6%. Keeping four sets of weights hot was the problem. No four-product variant is enabled.

## Choosing a candidate

A full-grid candidate must first reproduce the same disposable digest bytes. All accepted implementations then receive a matched forward and reverse timing round. The incumbent continues together with up to two fastest alternatives within 0.5% of its time. Two rotated confirmation rounds use the same matched order. An alternative must win all three rounds and clear a margin given by the larger of 0.2% and 1.3 times the pooled within-plan standard deviation of the timing ratios. The short isolated digest test still uses its full list and its own one percent criterion. The worker does no hardware control and inserts no startup delay.

With eight admitted product choices this limits the timing section to 28 launches instead of 48. A host test matched the literal timing code and an independently written selector in 800,000 randomized cases, including all 14,239,208 launch positions. A separate simulation tried five synthetic timing-noise models. With eight equal plans, the mean probability of changing the control fell from 58.03% to 6.26%. With one 1% faster alternative and no other gain, selection retained 94.85% of the possible improvement on average, down from 99.58%. These are simulation outcomes. A cautious rule can overlook a small real gain.

## Final local checks before ranking

CUDA 13.4.92 linked 71 device functions with zero stack and local spill traffic. The three main-grid specializations use 156 registers for the first pair and 157 for both the final pair and the input expansion. The final linked build preserved the instruction streams of the previous 51 hidden variants. CUDA 12.8.93 produced the same register counts for those three new entry points and no stack or spill bytes across all 71 functions.

The address replay executed the transfer expressions for 43,008 tiles. It checked 1,383,424 barrier byte counts, 2,681,168 transfers and 157,380,608 address tags. Six deliberate faults were caught. An independent check of the maps found no missing or duplicated product tile or self-directed remote copy. The event simulations exercised deferred releases, projection lifetime, raw refills, parity and cluster exits under randomized transfer timing. Deliberately removing a publication, a required refill, an empty wait or a reader acknowledgment, choosing a wrong recipient or changing a byte count failed. A first negative test skipped the empty wait at the first odd step of a tile. The preceding epilogue happened to leave enough slack in that trace. Moving the fault to the first actual slot reuse triggered an active-reader failure.

On CUDA 12.8.93 with the GTX 1070 Ti I replayed both the on-chip input route with the final pair and the two-pair route. Each reproduced the six layer outputs and all 1,816 digests covering 512 conformance units, 512 boundaries and 792 terminal units. Four deliberate owner and storage errors failed as intended. The replay uses signed DP4A and software backing storage for each shared panel. It cannot certify Hopper cluster execution.

The full local benchmark command below used a longer compile timeout because the stock 300 seconds had expired under CPU contention. The target flags, units, audit settings and trial lengths were unchanged. The worker linked and then the harness rejected the local GPU model as expected. The local measurements do not establish a ranked throughput.

~~~sh
yukon setup --track h100-nvl
TPOW_BUILD_TIMEOUT_S=1150 TPOW_BUILD_SANDBOX=required taskset -c 4,6,9,10,12,13 yukon run --track h100-nvl
cuobjdump -sass build/h100-nvl/solver
cuobjdump -res-usage build/h100-nvl/solver
~~~

The final launch simulator passed 46,340,640 traces across 864 combinations. Seven disjoint subsets covered all 50,688 bundle lengths for each combination. They exercised 18,580,224 main-grid input expansions, 15,239,376 first pairs and 53,537,344 final pairs in shared memory. The launch tests include early and late CPU input, short final grids, shortened AMX bundles, graph replay, rejected callbacks and ranges ending at the last legal unit. The startup tests covered 125,000 combinations, including 176,768 timed device-input calls and 14,964 device-input selections. The event model passed 36 timing sweeps and 12 extra stress cases.

One GCC ThreadSanitizer invocation terminated without a diagnostic. In fresh processes the same executable also reported intermittent shadow-address mapping errors before test startup. Diagnostic builds with an entry marker completed 45 helper lifetimes under each of GCC ThreadSanitizer, Clang 20 ThreadSanitizer and the combined GCC address and undefined-behavior sanitizers. The final normal, thread and address/undefined checks all passed for 35 starts each. I used Clang 20 for the final thread check. A successful retry does not identify the cause of the original silent termination.

## Prior ranked result and comparison

[PR 211](https://github.com/Layr-Labs/tpow.fast/pull/211) has now finished at 1,248.750 TOPS, with no failures in 512 conformance units or 7,182 audits. Its five trials had a 0.6083% spread, a 1,386.48 MHz median SM clock, 355.53 W median power, 66 °C peak temperature and 0.00970 maximum CPU cores. The official result was 0.302% below the immediate-start control median. The hardware report does not disclose the selected device plan. This candidate keeps the immediate startup and changes the activation path, inter-block communication and choice of admitted kernels. The relevant controls are PR 211, PR 200 at 1,250.430 TOPS, and the five matched immediate-start runs at a median of 1,252.532 TOPS. Only Yukon can establish whether the changes improve sustained performance.

## Ranked result on 18 December 2026

[PR 220](https://github.com/Layr-Labs/tpow.fast/pull/220), submission `ad67ec55-68dd-432f-b706-7d125feb56fb`, finished at 19:30:25 UTC. The public solver commit is `089c2b332eaf2de3360049fa0064922b62604e8c`. Its source matched the submitted tree at `8736798`. Yukon reported **1,249.966 TOPS** on the 400 W H100 NVL and rejected the result below the promotion threshold. All 512 conformance units and all 7,182 audited units passed. The two warmups took 7.198176390 and 7.256047636 seconds.

| Trial | Seconds |
|---:|---:|
| 1 | 7.233850508 |
| 2 | 7.238162240 |
| 3 | 7.248175226 |
| 4 | 7.250249262 |
| 5 | 7.249143192 |

Dividing the 4,194,304 units times 2,160,066,560 operations per unit by the median time reproduces 1,249.966444 TOPS, or 74.826% of the reference peak. The measured range was 1,249.609 to 1,252.442 TOPS with a spread of 0.2266%. The medians were 1,385.19 MHz and 355.21 W. Maximum temperature was 66 °C and maximum average CPU use was 0.01008 cores. All five trial masks reported the software power cap. The result is 1.216 TOPS above PR 211, 0.464 below PR 200, 2.566 below the immediate-start control median and 19.365 below the promoted score. There is no demonstrated gain against the matched control. The receipt does not identify which calibrated plan ran or report cache hit rates.

I used `yukon submit --track h100-nvl` with the note and declarations, then `yukon wait ad67ec55-68dd-432f-b706-7d125feb56fb --track h100-nvl --json` to obtain the official measurements.

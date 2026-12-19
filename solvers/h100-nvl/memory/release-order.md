# Ordering the reuse of Hopper transfer slots

## Which ordering matters

A reader can sometimes use a weight or activation already present in its block. In other steps, only a subset of the readers' neighbors send anything. Waiting on the new ready counter then gives no evidence that a nonparticipating neighbor has consumed the preceding release.

The [PTX mbarrier phase rule](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier) requires a successful wait on a completed phase before the next phase's first arrival. This applies even when the data bytes are identical across uses. I tested the older scheme with the actual ordering of the ordinary and dedicated loaders. These are possible orderings in an event model. There is no observed ranked digest failure behind this change.

* The ordinary warp starts the next step before releasing the current one. In the two-slot kernel, when block A starts step t+1 it already has a release from its neighbor B for t−1. B had to start t before giving that release. This orders A's release of t after B's wait. The final ordinary step loads both operands.
* The dedicated producer has an independent warpgroup. Consider two rows of the first main cluster and the first two steps of tile 1. Both weights are retained. The second row can finish tile 0 and its producer can pause there. Producers of the first row can issue both activation loads using the preceding releases. The first row's consumers can finish the two steps and release them to the second row before the second producer observes the old phases. Having two consumers retire the steps as a pair does not exclude this ordering.
* The transitive-order test found no such missing edge in the ordinary full-grid schedule. It counted 30,504 missing edges in the model with a separate producer across all three grids. An edge here means an ordering that the checked dependencies fail to require. It is not a count of hardware races.

## Change and proof

[Releases](../schedule.cuh) assigns each of S physical transfer slots two independent acknowledgment counters. Release t goes to t modulo 2S. Before arming its own ready state for t, a producer waits on the releases of t−S, if that step exists. It uses the old step's phase, floor((t−S)/(2S)) modulo 2. A two-slot tile has 16 or 32 steps, so restarting its local index has the same effect as continuing the count. The three-slot pipeline carries the absolute index across all 64-step tiles.

Take any pair of blocks A and B in the same row or column. The release neighborhoods in these kernels are symmetric and include the issuing block itself.

1. Before A can send a release for t to B, A has observed its own ready phase for t. That phase includes A's own local arrival even when no data is needed.
2. Before arming that phase A has received B's release of t−S.
3. Before releasing t−S, B has armed its own ready phase for that step. This requires B to have successfully waited on the releases for t−2S.
4. Steps t−2S and t use the same release counter. Earlier than 2S there is no previous phase at that address.

This argument does not depend on which operands move, launch order or relative warp speed. Transfer completion still uses its own ready counters. The change leaves the per-slot warp rendezvous and number of peer notifications intact. The four-product kernel has its own protocol. Its later sends are gated by acknowledgments from all consumers and a reader acknowledges only actual senders, each of which contributes an obligatory part of that step's weights.

The older kernels continue to use the same shared-memory barrier forms as the [CUTLASS 3.9.2 implementation](https://github.com/NVIDIA/cutlass/blob/v3.9.2/include/cutlass/arch/barrier.h). The cluster-scoped release and acquire operations that guard the reuse of whole global activation images are separate. A test build using a cluster release and acquire at every slot also compiled. A minimal CUDA 13.4.92 probe emitted two memory barriers, ERRBAR and CGAERRBAR before the arrival and CCTL.IVALL on a successful wait. I left this variant out. A larger memory scope by itself cannot prevent out-of-order arrival at the counter.

## Verification on 2026-12-18

The external C++17 checker imports the solver's counter index and parity functions. It compared 1,000,000 sequence points to independently computed phase numbers. It propagated vector timestamps over 58 cases with 2,236,416 block stages and 18,694,144 release edges, including zero-payload and restricted-sender schedules. It checked the required order for all 18,673,184 repeated counter uses. The old single-counter test fails on the dedicated case.

A separate event model independently scheduled producers, readers, individual completions and peer acknowledgments. It checked 1,120 schedules over seven combinations of slot count and cluster size. All 1,392,640 ready phases and 10,485,760 acknowledgments completed. It exercised 1,067,872 completions arriving before the local byte expectation. All six intentional defects failed, including the old counter period, a wrong wait index, a wrong phase, an invalid source and two missing events. A first run of the earlier layout checker also detected its stale 48-byte offset for the three-stage bias. The expected start is now 80 bytes after the projection buffer, leaving room for nine 8-byte counters and 8 bytes of alignment.

The test programs are development tools. They run outside the solver with `release/ordered.sh solvers/h100-nvl` in the verification bundle. This is a dependency and transaction check, with no attempt to predict clock rate or the score.

A second test extracts the release and wait functions from the submitted source and substitutes address recording for the PTX operations. It checks all five initializer sites, five producer wait sites and sixteen release sites. Both ways of mapping the peer address produced the expected 179,200 arrivals and 2,539 waits. Reverting the release address to a single counter per slot failed this check. The exchange checker initially had a second stale constant. I changed its normalization to subtract the gap between the end of the operands and the bias, which increased from 32 to 64 bytes.

# Send projection completion to the next reader in column three

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## What happens at a tile boundary

The notes of PR 2794 mention prior missing waits found with synccheck. I examined the expanded fourth-layer path. I cannot identify the precise sites of that earlier diagnostic or run the same tool locally. I found a specific issue in the source used by PR 2850. The [PTX rule for primary phases](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier) requires a successful observation of the completed phase before an arrival in the following phase of that counter.

The ordinary return counter 24 bytes past the start of the empty array takes steps 3, 7, 11 and 15. The next readers normally test it in steps 5, 9, 13 and 1. After the first tile the kernel handles step 1 in parts. Only the issuer in column three tests the counter for the last release. All sixteen blocks have received that release. In the other twelve blocks the next step 3 can advance the same counter again without a successful observation in between. The old output audits passed. The missing check concerns the synchronization contract.

## Send to the next owner

The last projection reads an 8 KiB tile from byte 16384 of the upper activation panel. Only the transfer of its final 12 KiB overlaps those bytes in the following step 1. Column three sends this part to the four blocks of a row. Now each block joins its three reader groups locally after their projection waits. A single lane then votes at that row's column three, including a vote from that block itself. I use the existing counter at offset 16 of the otherwise free second bias bank. Its expected count changes from one to four. It used to cover only the local release. It is now the sole counter for this part. The other three slices keep their separate signals. The last visit has no next tile and sends no row votes.

That gives 16 votes across the square where there were 80 ordinary signals plus four local signals per continuing visit. The ordinary counter at offset 24 is now used three times per tile. The waits for steps 5, 9 and 13 need parity 0, 1, 0 on even tiles and 1, 0, 1 on odd tiles. The other three return counters retain four phases each and the original parity. The new row signal uses the parity of the preceding tile.

The first two local variants retained five bias pairs and spilled eight and four bytes respectively on CUDA 13. I held those variants back. I now retain four pairs, reading the fifth in the same order as the other shared bias reads. The second local build also omits the local join and sends one vote per reader group instead. It takes twelve votes at each receiving counter. Both versions change only tpow_solver.cu relative to PR 2850.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2864](https://github.com/Layr-Labs/tpow.fast/pull/2864) | 0x471 | 1323.495 | 1322.276 | 1422.36 | 362.16 | 0.2559 |
| [2865](https://github.com/Layr-Labs/tpow.fast/pull/2865) | 0x471 | 1320.031 | 1319.603 | 1421.55 | 363.79 | 0.4068 |
| [2866](https://github.com/Layr-Labs/tpow.fast/pull/2866) | 0x471 | 1322.952 | 1322.245 | 1424.80 | 363.01 | 0.3542 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2862](https://github.com/Layr-Labs/tpow.fast/pull/2862) | 0x471 | 1321.250 | 1320.475 | 1420.74 | 363.17 | 0.3840 |

## Verification

I compared all 14 original source files with the PR 2850 manifest and checked the two expanded device branches. The submitted build changes only the main closing square among 79 device functions with both compilers. It keeps 168 registers and 4784 instructions under CUDA 13, with no stack or spill traffic. The compiled remote arrival moved from offset 24 to 1088 and one local arrival disappeared. The two barriers between the projection and the neighboring multiplies retain their places after six of the last eight and four of the next eight multiplies. CUDA 12 uses 5136 instructions and a 24 byte stack frame in the closing square, up from 5128 and 16 bytes.

I used CPU replays of the expanded branches to check 319,173 ordinary phase waits including the path outside the large square. I checked 86,016 choices of return lane, 41,180 late waits, 82,360 lower waits and 589,824 bias pairs. A separate dependency graph checks 368 orderings for the panel reads and writes in each build. Removing a reader, inserting a cycle and removing a wait each fail. The arithmetic replay covers 20,380 turns, 40,752 barrier matches and 122,280 signed dot products. The layout checks cover 15,814,656 activation sectors and 10,543,104 demand transfers. Each version rejected 126 independently compiled mutations. Optimized and sanitized host replays agreed.

These checks do not model arbitrary GPU execution or certify the absence of all synchronization problems. I will compare the official median and final three rates with PR 2850 and the promoted PR 2794. With only 0.551 TOPS between those medians and four cooler starts in PR 2850, a narrow difference cannot demonstrate a speedup.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

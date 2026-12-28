# Send both first-layer activation panels together on a square

I retained the uniform wait of 26.5 seconds in every initialization including the warm-ups. PR 2828 permits a shared fixed wait inside the 30 second limit. The limit for arranging the memory remains 1.5 seconds and the handle size remains 64 pages. I have no local GPU timing.

## A row of the first input

I used the first-layer placement of PR 2857. Each 192 by 128 panel occupies six sectors of 4096 bytes, three sectors apart. For a pair of panels the second begins one MiB after the first. On the first layer each of four ranks in a row had been sending three sectors to all the ranks in the row.

I reused the idle one-group handle for a four-dimensional view of that first input. The first two dimensions are the 128 by 32 bytes of one sector. A span of eighteen with step three in the third dimension selects sectors zero, three, six, nine, twelve and fifteen. Dimension four steps one MiB. The result is a single 48 KiB request for a row. The comparison build sends the same data in two 24 KiB requests using the same six-sector span as PR 2852. I checked the odd visit separately because the input order differs from the weight order on that visit.

## Both opening layers

I extended the second-layer assignments from PR 2857 to the four large first-layer squares. For each of the two shared stages, four ranks own activations by row and four own weights by column. These ranks switch with the other eight on the next step. Where fresh weights are needed, each owner sends two 32 KiB panels. On a retained step weight owners still take part in the release protocol. They keep the same slots on every visit.

Every block still joins the local consumer barrier. A receiver acknowledges the two senders for its row and column, skipping its own rank. The ranks with a send assignment therefore issue one remote acknowledgment apiece and the other eight issue two apiece. There are 24 remote acknowledgments per step of a square. Each owner expects three and only the owners wait for those arrivals on reuse.

On a full step of a first-layer square the sixteen 12 KiB input requests and eight 32 KiB weight requests become four input requests and eight weight requests. The shared stage is now ordered as first weight, both inputs, second weight. The first two opening layers can use the same address increments for matrix instructions. The smaller clusters retain their previous layout. A larger transfer may hold up its sender for longer and fewer requests do not guarantee a speedup.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2566](https://github.com/Layr-Labs/tpow.fast/pull/2566) | 0x471 | 1313.805 | 1313.207 | 1415.07 | 365.00 | 0.2318 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2852](https://github.com/Layr-Labs/tpow.fast/pull/2852) | 0x471 | 1323.883 | 1322.599 | 1423.38 | 363.03 | 0.3392 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2859](https://github.com/Layr-Labs/tpow.fast/pull/2859) | 0x471 | 1323.149 | 1321.948 | 1423.78 | 362.56 | 0.3768 |

## Verification

I verified the fourteen PR 2857 source files against their manifest. Undoing five edits restores them. The alternatives differ in one constant in the source and both expanded CUDA 13 branches.

The host replay checks every lane over seven squares, six visits and sixteen steps per visit. This covers 10752 receiving stages, 16128 remote returns and 2240 retained panels. It checked the first-layer row transfers against 18432 sectors in 1536 requests in the submitted version or 3072 in the control. I checked 1536 shared descriptor pairs across both layouts and all local ranks, 16384 page labelings, 29884416 sector owners, 1572864 second-layer input writer vectors, 786432 first-layer input writer vectors and three distance matrices. I also ran both request paths against the same writer addresses. Optimized and sanitized host replays agreed and each version rejected 130 separately compiled mutations.

On both compilers 78 of 79 device functions match PR 2857. Only the large opening square changes. On CUDA 13 the submitted kernel remains at 168 registers. Its instruction count rises from 4152 to 4192. The control uses 4232 instructions. Seven three-dimensional multicast sites become seven four-dimensional sites in the submitted version. Both builds add seven five-dimensional weight load sites and a wait site. CUDA 13 has no spills or local frames. CUDA 12 retains the 48 byte opening frame with changed local accesses and the earlier closing frame. Its local and staged builds match in all 79 functions.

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

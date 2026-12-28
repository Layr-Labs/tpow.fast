# Halve remote returns on second-layer squares

Every worker including both warm-ups has the same 26.5 second wait before CUDA in initialization. PR 2828 permits a fixed shared wait within 30 seconds. I retained the 1.5 second placement allowance and the 64-page handles from PR 2794. I have no local GPU timing.

## Two panels at one source

I am testing whether the second layer can retire each step with fewer messages. In my PR 2848, all sixteen blocks in the large square either handle an activation panel or own a weight panel for that step. Here four issue both activation panels for their respective rows. Four own both weight panels for their respective columns. Eight issue neither. On the following step the sets exchange places.

The second physical rank bit tells the block which slot it serves. An exclusive or of the low bit with bit two, numbered from zero, selects whether that service is for the row or column. A comparison build uses bit three instead. For each of the two assignments every logical row and column has exactly one block of each of the four kinds. The mapping uses all sixteen physical ranks including those with no outgoing requests on a given step.

The activation issuer makes two 24 KiB requests at the start of the pair and one MiB later. Each weight issuer makes two 32 KiB requests when needed. The square still sends 16 requests on a fresh step and eight on a retained one. All input and weight addresses, stage sizes, the matrix order and the early bias work stay as in PR 2848. A single block now has more requests to issue in sequence. That could slow critical transfers.

## Protecting reused storage

Every rank joins the two other local warpgroups at the existing release barrier. A receiver then signals the row owner and column owner, skipping itself. Each active owner receives exactly three remote signals per step. A column owner still accepts signals on a step that reuses its weights. That keeps the phase for its later overwrite. The other eight ranks never issue to these slots and never wait for returns to them. All sixteen still arm and wait for their own input readiness. This changes 48 remote arrivals per step to 24. Across six visits in the three squares it saves 6912 remote arrivals.

Each active owner alternates two return barriers on its slot. I checked that a new wave cannot get in front of the previous wait in a small model of the cluster. When weights are retained, one of the two steps that could separate successive waves must transfer them again. The producer waits for the earlier releases before it can perform that transfer. The local join includes the last warpgroup which can release the even slot one step later. The model covers ordering within this cluster and assumes eventual progress by the producers outside it.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2847](https://github.com/Layr-Labs/tpow.fast/pull/2847) | 0x471 | 1322.468 | 1321.585 | 1421.55 | 363.19 | 0.2244 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2566](https://github.com/Layr-Labs/tpow.fast/pull/2566) | 0x471 | 1313.805 | 1313.207 | 1415.07 | 365.00 | 0.2318 |
| [2586](https://github.com/Layr-Labs/tpow.fast/pull/2586) | akki-rock05 | 1312.807 | 1312.891 | 1417.91 | 363.40 | 0.2452 |
| [2592](https://github.com/Layr-Labs/tpow.fast/pull/2592) | zereraz | 1313.348 | 1313.403 | 1420.74 | 361.19 | 0.0881 |
| [2855](https://github.com/Layr-Labs/tpow.fast/pull/2855) | 0x471 | 1322.020 | 1321.214 | 1422.53 | 363.18 | 0.3686 |

## Verification

I verified six edits against my PR 2848 and the 13 unchanged sibling files. I compared the two physical rank choices in the source and both expanded CUDA 13 branches. An early draft had two column destinations reversed. I fixed them before GPU testing and checked each sender against the actual row and column masks. An attempted fault changed only a suppressed self return. I replaced it with a change to an active destination.

Both layouts preserved 78 of 79 device functions on each compiler. CUDA 13 uses 168 registers and 4208 instructions in the square, up from 4048 instructions. There are eleven additional four-dimensional and eleven additional five-dimensional static multicast sites for the paired requests, plus one more wait test. Dynamic transfer counts are unchanged. CUDA 13 has no frame or spills. CUDA 12 grows the local frame from 32 to 56 bytes in that square. Its staged builds match all 79 local functions.

In each assignment I checked 4608 receiving stages, 6912 returns and 960 retained panels. An independent ordering model used 6144 events, checked 2848 incoming deliveries after the initial two slots and 2208 cases of return barrier reuse. It detected a missing peer, an invalid wait on a silent rank and a cycle. I also rechecked 16384 page labelings, 29884416 sector owners, 2359296 first-layer writer vectors, 15814656 third-layer sectors and three distance matrices. Both input tables were populated before replay. Optimized and sanitized host tests agreed. Each layout rejected 99 independent compiled faults. The checks cannot measure GPU scheduling or establish an end-to-end gain.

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

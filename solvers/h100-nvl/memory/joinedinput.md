# Transfer 48 KiB of second-layer input in a single multicast per row

I use a fixed 26.5 second wait during initialization in every worker, including both warm-ups. PR 2828 permits this within the 30 second limit. This test has the same 1.5 second placement allowance and 64-page handles as PR 2794. I have no local GPU timing.

## Combining two activations

In my PR 2856 each second-layer square has one activation sender in each row. The rank assignment alternates with the slot. There are four column senders for weights and eight blocks that only receive data. Here each activation owner uses one request for both panels. A local comparison keeps two separate requests to the same addresses with the new shared layout. The smaller clusters continue to use individual 24 KiB activation panels.

The new map has five coordinates. First a sector occupies 128 bytes by 32 rows. The third dimension spans seven sectors with step six, selecting two. The fourth traverses three groups spaced 80 KiB apart. The fifth traverses two panels spaced one MiB apart. The twelve sectors arrive consecutively in shared memory. The original source layout of PR 2847 has exactly these strides. The new descriptor occupies a spare slot in the existing map array.

A fresh step on a square takes four activation and eight weight requests. A step using retained weights takes only the four activation requests. Both save four requests over PR 2856. The payload per block is unchanged. The risk is that a large transfer takes longer to become ready than two smaller transfers. A faster supply of activation data need not help if weight delivery limits the step.

## Shared addresses

The first 32 KiB weight panel and the first 24 KiB activation panel keep their original positions. The next 24 KiB now hold the second activation panel. The last 32 KiB hold the second weight panel. Each stage still spans 112 KiB. I adjusted the weight destination and the shared descriptors used by the matrix instructions. The activation advance to the second panel is now 1536 units of 16 bytes from the first base and the weight advance is 5120 units. Starting from the fourth instruction in the first panel these increments are 1278 and 3584. The smaller clusters and layer one keep the original descriptors.

The remote return path of PR 2856 stays in place. Each of the eight owners receives three returns after the local joins. A block never waits for empty-buffer returns on a slot for which it has no ownership. It still waits for the data it consumes. Weight reuse therefore needs no change to the ticket phases.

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
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |

## Verification

I checked seven edit ranges against PR 2856 and the other 13 source files. The two versions differ by one constant in the source and both expanded CUDA 13 branches. The third and fourth layers do not change. On CUDA 13 the submitted square uses 168 registers and 4152 instructions compared with 4208 in the separate request build. It has eleven new five-dimensional multicast sites in place of 22 four-dimensional sites. All 78 other device functions match PR 2848. Neither version has a local frame or spills on CUDA 13. The CUDA 12 square has a 48 byte frame in the combined build and 56 bytes in the separate one. All 79 staged functions match their local builds on the older compiler.

I checked 1536 descriptor pairs covering both shared layouts on every rank, both slots and all three warpgroups. I tested the regular and narrow activation paths against the writer vectors, checked all 16384 page labelings, and replayed 4608 receiving stages including 6912 remote returns and 960 retained panels. An independent ordering model checked 2848 incoming deliveries after the initial two slots and 2208 cases of return barrier reuse. I rechecked the three distance matrices and 15814656 third-layer sectors. Optimized and sanitized host replays agreed and each build rejected 114 independent compiled faults. The checks cannot establish GPU scheduling or speed.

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

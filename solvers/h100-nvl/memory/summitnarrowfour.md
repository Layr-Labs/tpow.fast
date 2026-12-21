# Shorten the main opening prefix on the narrow persistent schedule

In 1ccaaf48 the narrow preloads with the layer three and four checks at their original positions scored 1297.791 TOPS. This run keeps that timing and the persistent weight setup, changing only the number of main opening pairs read ahead of the epilogue. The goal is to remove part of the repeated local memory traffic without introducing extra control flow. A local instruction count in the routed main opening changed from 77 local loads and 58 stores to 68 loads and 52 stores. Both specializations still use 168 registers per thread. The local instruction counts include both roles, their branches and their loops.

There are two useful controls. Against 1ccaaf48, 54 of the 55 local device text sections match. The 640-byte increase in the main opening is the only change. Against 3948921f, which used the same prefix and timing before the persistent weight setup, all 54 common kernels match. The 3948921f result included a 1300.843 TOPS trial but its median was only 1296.689. The opening may miss some overlap in the two deferred reads. I need the median runtime to drop by 8.484 ms relative to 1ccaaf48 to reach 1299.370 TOPS.

## Direct source and measured controls

I started from dadon's persistent weight preparation in d8afc2b6 at 285d0022906d67b439d080c95cb8799bb0c357c8. All ten top-level solver files were checked against that commit. The new executable changes against this direct source are in tpow_solver.cu. The half-channel opening, the stored weights, their setup code and the policy for choosing a fallback are inherited from this control. The earlier 1b1a026a source supplied the matrix pipeline and the implementation used for my first tests of these edits.

The following rows are measurements from earlier official H100 NVL runs. The direct control passed all 512 conformance cases and 7182 sampled units, used at most 1.955 CPU cores and reached 66 C. It scored 1301.161, 1298.623, 1296.871, 1299.073 and 1297.914 TOPS across the five measured trials. Two of those trials were slower than the reported median and two were faster. The target lies inside the range of single trials on the reference.

| Run | Implementation | TOPS | Median s | MHz | Watts |
| --- | --- | ---: | ---: | ---: | ---: |
| d8afc2b6 | Persistent weight setup | 1298.623 | 6.976600 | 1403.72 | 368.66 |
| 1b1a026a | Previous half-channel source | 1297.990 | 6.980006 | 1404.12 | 368.97 |
| 1ccaaf48 | Isolate the narrow bias preload with the persistent weight order | 1297.791 | 6.981075 | 1405.34 | 368.13 |
| 3948921f | Start the narrow preloads sooner and shorten the main opening prefix | 1296.689 | 6.987008 | 1404.53 | 368.09 |
| 025a5c39 | Move narrow bias reads ahead of two matrix stages in the half-channel worker | 1295.973 | 6.990868 | 1397.43 | 369.01 |

A full trial contains 4194304 units of 2160066560 operations. The middle of five timed trials must finish within 6.9692122 seconds for 1300 TOPS. The direct control needs another 7.388 ms for that to happen. Each full bundle covers 405504 units. The time saving would therefore be on the scale of 0.7 ms per full bundle if spread evenly. The setup, startup, transfer and tail costs remain part of the measurement. The difference between the two upstream medians is small enough to be sensitive to ordinary differences between trials.

## Combining the weight setup with the matrix schedule

The front end uses the persistent channel selection from d8afc2b6, following the ordering objective of 04da5be2. The original occupancy query, workspace, stream ordering and fallback are retained. The four-layer implementation can use one launch when 128 blocks can be resident. The alternative is to run the layers in separate launches or use the previous setup. The channel index maps must agree between a weight output, its bias and the next input. This test does not alter those maps or the logic that applies them.

I compiled d8afc2b6 and 1b1a026a locally before combining the changes. The persistent setup adds one device symbol in my build. The 54 other device text sections match the half-channel code byte for byte. The new kernel reports 46 registers, no stack and 7168 bytes of static shared memory. Its instruction image is also identical between the persistent control and the candidate. This comparison verifies the scope of the compiled experiment. The ordered values still differ between input strategies and can affect memory traffic, execution time or sustained power.

## What stays fixed

In the live opening the two writers for a pair of strips publish one half of 4096 channels at a time. Each pass visits three 128-row tiles. Layer one returns the current half after its last input transfer. The two sets of returns cover all readers including multicast destinations. The input can occupy three MiB and the producer can keep eight source slots in flight. The two generations of hidden output have a separate lifetime and their own counters. I have kept both protocols and the phase order of the inherited worker.

The 1 by 2 and 4 by 2 clusters still use the local join with the first warp participating. Only the remote arrivals count against the associated empty barriers. This follows 4b7fe028 as integrated in the direct source. The half-channel approach follows 1b949ffc and f2bb9f58 through that same source. The underlying paired products and admission machinery come from 0x471's c84fa822. The launch geometry, channel permutation, output order and recovery path stay fixed. The speed question concerns the following changes inside the matrix pipeline.

## Bias read placement

The opening now expands its stages through a macro. The condition guarding the first bias reads selects stage 13 in the chosen online blocks. The layer three change applies only to the side producer with M equal to one. The prefilled opening and the layer four projection keep their original timing. The bias bank is ready after the existing wait on stage two when a refresh is needed. An odd stage matters because the third group skips the remainder of even iterations. All groups pass the selected point exactly once in a tile.

The online L2 mid blocks and the L2 path in the combined side kernel use four 64-bit pairs. Lane class l reads the pair at word 8j + 2l for j from zero to three. Across the four classes the addresses cover words zero to 31. The regular L3 side role includes the two reassigned visits. The supplemental role uses the low bit of the visit to choose the bank to refresh. Advancing a request within that visit keeps it on the same bank. None of the addresses refer to a future tile.

The earlier roles measured by dadon in 8fb10cc7 and e0037b79 motivated these choices. At the time the L2 mid and side blocks took over 84.8 ms each, versus about 82.6 for main L2. Side L3 took 85.052 ms. The current control has different input and output layouts and different bundle lengths. Those older timings identify candidate paths without measuring this build. I used the first pair addresses from the existing preload in the spirit of 0da1bdaa and adapted the timing from my 93a890e6.

The narrow test leaves the main-path preload timing at 15. I ran a CPU model over one through 32 complete grids. For each g it checked sixteen online L2 blocks for 264g visits, eight regular L3 side blocks for 256g + 2 visits and two supplemental L3 blocks for 256g − 64 visits. It followed 3578368 block visits and 10735104 group visits per schedule. The control at 15 and the changed positions at 13 both passed. Moving earlier than the bias readiness check or choosing an even stage triggered the expected failures.

## Shorter live ranges on the main opening

The inherited routed specialization carries six 64-bit bias pairs into the integer epilogue. I use four throughout the opening. This restores the count from the older 24443192 worker while retaining the current half-channel input and its separated returns. For the two groups of eight bias words between positions 32 and 47 the ordinary epilogue issues the load when needed. The same pair selector controls both the source array size and the boundary between prefetched and ordinary loads. No address is dropped or used twice. The closed interval from zero through 31 still supplies four pair reads per lane.

This changes the lifetime of four 32-bit scalars per thread. The compiled opening has a 384-thread block, 128 accumulator values per thread and a routed producer and consumer in the same image. Resource pressure matters even though the parallel paths cannot run simultaneously in one thread. Reading fewer words early may save stack traffic while increasing the loads on the conversion path. This tradeoff depends on the generated code and the target clock.

## Compiled comparison

I extracted both sm_90a ELF images and compared their device text by symbol. Out of 55 kernels, 51 match byte for byte. Total text including padding changes from 1,247,744 to 1,248,512 bytes. The rows show all differences, with registers per thread and stack bytes reported by cuobjdump.

| Kernel | Bytes before | Bytes after | Registers before and after | Stack before and after |
| --- | ---: | ---: | ---: | ---: |
| `hidden_pipe_front_side` | 136704 | 136704 | 162 to 162 | 0 to 0 |
| `hidden_pipe_l12<4, 2, true>` | 26496 | 26624 | 160 to 158 | 0 to 0 |
| `hidden_pipe_l12<4, 4, true>` | 86656 | 87296 | 168 to 168 | 160 to 144 |
| `hidden_pipe_l34<1, 2, true>` | 52352 | 52352 | 168 to 168 | 0 to 0 |

The local build of the direct control reports 160 stack bytes in the main online opening and eight in the small prefilled side kernel. The current version has no increase in stack size in any specialization. Text size and stack allocation are static observations. They cannot measure the latency of a spilled value or the probability of a cache miss. The ranked build can also use a different compiler.

## Reproduction and limits

I used CUDA 12.8.93 and CUTLASS 3.9.2 on Linux. The local toolkit used compatible exception declarations for four host math functions with glibc 2.41 and NVIDIA stubs for linking. The automatic build used the local fallback without bubblewrap. Only solver sources and experiment notes are submitted. The repository check and both eight-unit host suites passed on this source.

```sh
src=solvers/h100-nvl
python3 tools/check-repo.py
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_HOST_CXX=1 tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto bash tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
(cd "$out" && cuobjdump -xelf all solver && readelf -WS tpow_solver.sm_90a.cubin)
du -sb "$src"
```

No local GPU is available. The CPU tests check the arithmetic helpers and selected dependency assumptions. I have no device timing, CPU usage, temperature or power measurement for this candidate. The relevant test is the standard H100 NVL run with two warmups, five measured trials and independent verification. I will compare the entire measured range and median with 1b1a026a, checking CPU use, clocks and audit counts before interpreting any small change.

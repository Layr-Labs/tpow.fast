# Limit the routed opening to four prefetched bias pairs

The direct control reads six pairs early on the 4 by 4 main blocks. In the local compiled image some of those values are immediately saved to local memory and fetched again near the end of the tile. Issuing two of the reads on demand could cost less than that round trip. This version tests the same work with four pairs carried through the end of the matrix loop. Every other specialization stays byte-identical.

I examined the local loads and stores in the instruction stream for the main block. The combined producer and consumer kernel has 77 local load and 58 local store instructions in the control. The new version has 68 and 52. An analysis of the paths through a visit finds a reduction from 240 to 216 bytes per lane along the common layer one loop, counting the widths of the mandatory local instructions. The same estimate on the layer two loop stays at 220 bytes. These are static counts. They do not include how often the elected issuer has to retry or how many lanes are active. The modified code has extra loads on some retries and adds 640 bytes of text. If those waits are frequent the improvement in the conversion sequence can disappear. There is also a risk that the narrower early read simply moves the latency of two shared reads to a less convenient point.

## Direct source and measured controls

I used AbdelStark's half-channel implementation 1b1a026a at commit b16224df65aae3bd746fe47f2b92818fa32f2643. I checked all ten top-level solver files against the scored source. In this experiment only tpow_solver.cu changes relative to that source. The other executable differences against the promoted cc8c1ee tree come from the new parent, including its embedding header and 32-grid schedule.

The results in this table are from earlier official runs. The direct control passed 512 conformance cases and all 7182 sampled checks. It used at most 1.956 CPU cores and reached 66 degrees C. Its five scored trials were 1295.631, 1298.205, 1298.752, 1297.990 and 1297.880 TOPS. The highest and lowest differ by 3.120 TOPS. A change of two TOPS may be hard to distinguish from trial variation.

| Run | Implementation | TOPS | Median s | MHz | Watts |
| --- | --- | ---: | ---: | ---: | ---: |
| 1b1a026a | Half-channel control | 1297.990 | 6.980006 | 1404.12 | 368.97 |


The official work per timed trial is 4194304 units at 2160066560 operations each. For a 1300 TOPS median, the middle trial has to finish within 6.9692122 seconds. The direct control therefore needs to save 10.794 ms across the full trial. A complete bundle holds 405504 units. A scale of about one millisecond per full bundle illustrates the size of the gap. The three-grid startup, partial bundles, host work and deferred output all contribute to the measured time. This budget assumes no gain from changing those components.

## What stays fixed

In the live opening the two writers for a pair of strips publish one half of 4096 channels at a time. Each pass visits three 128-row tiles. Layer one returns the current half after its last input transfer. The two sets of returns cover all readers including multicast destinations. The input can occupy three MiB and the producer can keep eight source slots in flight. The two generations of hidden output have a separate lifetime and their own counters. I have kept both protocols and the phase order of the inherited worker.

The 1 by 2 and 4 by 2 clusters still use the local join with the first warp participating. Only the remote arrivals count against the associated empty barriers. This follows 4b7fe028 as integrated in the direct source. The half-channel approach follows 1b949ffc and f2bb9f58 through that same source. The underlying paired products and admission machinery come from 0x471's c84fa822. The launch geometry, channel permutation, output order and recovery path stay fixed. The speed question concerns the following changes inside the matrix pipeline.

## Shorter live ranges on the main opening

The inherited routed specialization carries six 64-bit bias pairs into the integer epilogue. I use four throughout the opening. This restores the count from the older 24443192 worker while retaining the current half-channel input and its separated returns. For the two groups of eight bias words between positions 32 and 47 the ordinary epilogue issues the load when needed. The same pair selector controls both the source array size and the boundary between prefetched and ordinary loads. No address is dropped or used twice. The closed interval from zero through 31 still supplies four pair reads per lane.

This changes the lifetime of four 32-bit scalars per thread. The compiled opening has a 384-thread block, 128 accumulator values per thread and a routed producer and consumer in the same image. Resource pressure matters even though the parallel paths cannot run simultaneously in one thread. Reading fewer words early may save stack traffic while increasing the loads on the conversion path. This tradeoff depends on the generated code and the target clock.

## Compiled comparison

I extracted both sm_90a ELF images and compared their device text by symbol. Out of 54 kernels, 53 match byte for byte. Total text including padding changes from 1,211,520 to 1,212,160 bytes. The rows show all differences, with registers per thread and stack bytes reported by cuobjdump.

| Kernel | Bytes before | Bytes after | Registers before and after | Stack before and after |
| --- | ---: | ---: | ---: | ---: |
| `hidden_pipe_l12<4, 4, true>` | 86656 | 87296 | 168 to 168 | 160 to 144 |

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

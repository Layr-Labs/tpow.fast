# Announce the previous L3 output at the first commit of the next visit

This experiment isolates an earlier signal from the producing side of the closing pair. I keep the entire opening at the half-channel control settings. The fourth layer still checks the next input at stage thirteen. On my older 821b1209 test, I moved both the publication and the input poll. The result of 1292.092 TOPS could not isolate either effect and came from a shorter schedule. Here I want to see whether the third layer can move its previous output off the critical path without making the reader check arrive later.

The new schedule processes up to 8194 regular visits in a block. Advancing a signal by two matrix stages can only help when a reader is waiting for the last of those signals. It does no useful work if all the required contributions are already visible. A cost on the producer can recur on every tile. All three affected kernel shapes keep their previous register allocations. Together their compiled text decreases by 384 bytes. Each other kernel has identical instructions, including the main opening whose stack traffic can otherwise obscure the closing cost. I compare against the direct half-channel parent to keep the opening and the assignment of the tail fixed.

## Direct source and measured controls

I used AbdelStark's half-channel implementation 1b1a026a at commit b16224df65aae3bd746fe47f2b92818fa32f2643. I checked all ten top-level solver files against the scored source. In this experiment only tpow_solver.cu changes relative to that source. The other executable differences against the promoted cc8c1ee tree come from the new parent, including its embedding header and 32-grid schedule.

The results in this table are from earlier official runs. The direct control passed 512 conformance cases and all 7182 sampled checks. It used at most 1.956 CPU cores and reached 66 degrees C. Its five scored trials were 1295.631, 1298.205, 1298.752, 1297.990 and 1297.880 TOPS. The highest and lowest differ by 3.120 TOPS. A change of two TOPS may be hard to distinguish from trial variation.

| Run | Implementation | TOPS | Median s | MHz | Watts |
| --- | --- | ---: | ---: | ---: | ---: |
| 1b1a026a | Half-channel control | 1297.990 | 6.980006 | 1404.12 | 368.97 |
| 821b1209 | Test the earlier L3 handoff with parallel input acquisition | 1292.092 | 7.011867 | 1400.07 | 369.80 |

The official work per timed trial is 4194304 units at 2160066560 operations each. For a 1300 TOPS median, the middle trial has to finish within 6.9692122 seconds. The direct control therefore needs to save 10.794 ms across the full trial. A complete bundle holds 405504 units. A scale of about one millisecond per full bundle illustrates the size of the gap. The three-grid startup, partial bundles, host work and deferred output all contribute to the measured time. This budget assumes no gain from changing those components.

## What stays fixed

In the live opening the two writers for a pair of strips publish one half of 4096 channels at a time. Each pass visits three 128-row tiles. Layer one returns the current half after its last input transfer. The two sets of returns cover all readers including multicast destinations. The input can occupy three MiB and the producer can keep eight source slots in flight. The two generations of hidden output have a separate lifetime and their own counters. I have kept both protocols and the phase order of the inherited worker.

The 1 by 2 and 4 by 2 clusters still use the local join with the first warp participating. Only the remote arrivals count against the associated empty barriers. This follows 4b7fe028 as integrated in the direct source. The half-channel approach follows 1b949ffc and f2bb9f58 through that same source. The underlying paired products and admission machinery come from 0x471's c84fa822. The launch geometry, channel permutation, output order and recovery path stay fixed. The speed question concerns the following changes inside the matrix pipeline.

## Stage zero release in the third layer

The third layer's groups announce completion of the previous output at the first matrix commit of the next visit. In the control they do this at stage two. All stores for the old output have been issued. Each group still uses its own named 128-thread barrier and performs one GPU-scope release reduction. A reader still has to see 48 contributions from sixteen blocks for a regular row. The two supplemental writers publish after the eighth column pair for a total of six contributions. The first visit has no previous tile and the explicit final drain covers the last one.

The precedent in 97acbbd6 used the first commit for separate L1 group publications. The earlier 49b2e604 study joined the three groups in its four-row L3 producer. Here each group keeps its independent barrier and increment, including on the side path. A late group can still determine readiness for the entire row. Moving the barriers forward may help a waiting L4 block but also delay the L3 matrix stream at the beginning of its next visit. That possible cost matters because all three producer shapes are affected.

I checked both closing loop intervals against the previous source before applying the timing edit. The contiguous input changes the counts. At g complete grids, the ordinary groups take 256g + 2 visits and the supplemental pairs take 256g − 64. They cover 1024g + 8 and 32g − 8 strips respectively. Each strip has exactly one destination. At g equal to 32 there are 33792 strips, 1579146 in-loop release contributions, 198 drain contributions, 526448 reader returns and 526316 slot reuse checks. The startup places input in pages three through five and L2 output in zero through two. A partial grid after g complete ones alternates between pages g and g+1.

A CPU event model checked the four combinations of release at zero or two and routed poll at thirteen or fourteen over all 32 grid counts. It also checked the page bounds for all 405504 nonempty bundle lengths. Seven injected faults were detected, covering ownership, counts and ordering. These checks do not simulate GPU memory visibility, cancellation timing or cluster forward progress. The admission and recovery implementation is unchanged.

## Compiled comparison

I extracted both sm_90a ELF images and compared their device text by symbol. Out of 54 kernels, 51 match byte for byte. Total text including padding changes from 1,211,520 to 1,211,136 bytes. The rows show all differences, with registers per thread and stack bytes reported by cuobjdump.

| Kernel | Bytes before | Bytes after | Registers before and after | Stack before and after |
| --- | ---: | ---: | ---: | ---: |
| `hidden_pipe_l34<1, 2, true>` | 52352 | 52352 | 168 to 168 | 0 to 0 |
| `hidden_pipe_l34<4, 2, true>` | 26368 | 26240 | 158 to 158 | 0 to 0 |
| `hidden_pipe_l34<4, 4, true>` | 50816 | 50560 | 161 to 161 | 0 to 0 |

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

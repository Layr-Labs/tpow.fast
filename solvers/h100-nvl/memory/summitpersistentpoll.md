# Isolate the main L4 input poll on the persistent worker

Starting from d8afc2b6, I am changing only the stage of the next input check for the routed main L4 path. In the comparison between 71c5bef3 and 2d68b268 my later wait increased the measured median by only 0.014 TOPS. Both entries used the early L3 release and the narrow bias preloads. Both were about 1.6 TOPS down from their respective comparisons with the previous weight setup. That leaves a question about the L4 read when the L3 producers still signal at stage two.

For this comparison I have left the timing of every producer and every bias load at its position in d8afc2b6. Only the routed four by four closing kernel changes in my local build. That makes this a test of whether freeing the buffer earlier helps the original producer schedule. The main closing kernel needs an extra register but no stack allocation. The layer four poll must still complete before the first transfer from the next row.

## Direct source and measured controls

I started from dadon's persistent weight preparation in d8afc2b6 at 285d0022906d67b439d080c95cb8799bb0c357c8. All ten top-level solver files were checked against that commit. The new executable changes against this direct source are in tpow_solver.cu. The half-channel opening, the stored weights, their setup code and the policy for choosing a fallback are inherited from this control. The earlier 1b1a026a source supplied the matrix pipeline and the implementation used for my first tests of these edits.

The following rows are measurements from earlier official H100 NVL runs. The direct control passed all 512 conformance cases and 7182 sampled units, used at most 1.955 CPU cores and reached 66 C. It scored 1301.161, 1298.623, 1296.871, 1299.073 and 1297.914 TOPS across the five measured trials. Two of those trials were slower than the reported median and two were faster. The target lies inside the range of single trials on the reference.

| Run | Implementation | TOPS | Median s | MHz | Watts |
| --- | --- | ---: | ---: | ---: | ---: |
| d8afc2b6 | Persistent weight setup | 1298.623 | 6.976600 | 1403.72 | 368.66 |
| 1b1a026a | Previous half-channel source | 1297.990 | 6.980006 | 1404.12 | 368.97 |
| 71c5bef3 | Persistent weight setup with early side reads and first-commit publication | 1296.127 | 6.990037 | 1401.28 | 369.10 |
| 2d68b268 | Return the L4 slot first with persistent weight setup and early L3 publication | 1296.141 | 6.989962 | 1404.12 | 369.34 |
| e8c29d1f | Return the current L4 slot before polling on the earlier L3 schedule | 1297.783 | 6.981118 | 1404.93 | 368.33 |
| f914bce2 | Combine the earlier L3 signal with the narrow bias schedule on the half-channel solver | 1297.713 | 6.981493 | 1404.93 | 368.14 |

A full trial contains 4194304 units of 2160066560 operations. The middle of five timed trials must finish within 6.9692122 seconds for 1300 TOPS. The direct control needs another 7.388 ms for that to happen. Each full bundle covers 405504 units. The time saving would therefore be on the scale of 0.7 ms per full bundle if spread evenly. The setup, startup, transfer and tail costs remain part of the measurement. The difference between the two upstream medians is small enough to be sensitive to ordinary differences between trials.

## Combining the weight setup with the matrix schedule

The front end uses the persistent channel selection from d8afc2b6, following the ordering objective of 04da5be2. The original occupancy query, workspace, stream ordering and fallback are retained. The four-layer implementation can use one launch when 128 blocks can be resident. The alternative is to run the layers in separate launches or use the previous setup. The channel index maps must agree between a weight output, its bias and the next input. This test does not alter those maps or the logic that applies them.

I compiled d8afc2b6 and 1b1a026a locally before combining the changes. The persistent setup adds one device symbol in my build. The 54 other device text sections match the half-channel code byte for byte. The new kernel reports 46 registers, no stack and 7168 bytes of static shared memory. Its instruction image is also identical between the persistent control and the candidate. This comparison verifies the scope of the compiled experiment. The ordered values still differ between input strategies and can affect memory traffic, execution time or sustained power.

## What stays fixed

In the live opening the two writers for a pair of strips publish one half of 4096 channels at a time. Each pass visits three 128-row tiles. Layer one returns the current half after its last input transfer. The two sets of returns cover all readers including multicast destinations. The input can occupy three MiB and the producer can keep eight source slots in flight. The two generations of hidden output have a separate lifetime and their own counters. I have kept both protocols and the phase order of the inherited worker.

The 1 by 2 and 4 by 2 clusters still use the local join with the first warp participating. Only the remote arrivals count against the associated empty barriers. This follows 4b7fe028 as integrated in the direct source. The half-channel approach follows 1b949ffc and f2bb9f58 through that same source. The underlying paired products and admission machinery come from 0x471's c84fa822. The launch geometry, channel permutation, output order and recovery path stay fixed. The speed question concerns the following changes inside the matrix pipeline.

## Stage fourteen acquire in the fourth layer

In the routed 4 by 4 path the issuing thread can finish the current transfer, wait for its arrival and return the slot before polling the producer of the next row. Moving that poll to stage fourteen takes it out of the earlier loop. Once all prior stores are published the issuer still executes the existing proxy fence before stage fifteen issues the first transfer of the next visit. The first row passes the original initial check. The last visit has no successor to poll. The supplemental reader follows its original eight-visit progression with a stage thirteen check.

This protects two separate dependencies. Returning a slot depends only on the last transfer that reads that slot. Reading the next row depends on all of its producers. If the latter are late, a stage thirteen wait can delay the return that lets the next producer proceed. The later check shortens that chain at the price of one fewer matrix stage to cover the polling latency. Any extra registers required for the split schedule can also erode the savings. The producer's check for permission to overwrite an old slot is independent and stays before the final transfer.

I checked both closing loop intervals against the previous source before applying the timing edit. The contiguous input changes the counts. At g complete grids, the ordinary groups take 256g + 2 visits and the supplemental pairs take 256g − 64. They cover 1024g + 8 and 32g − 8 strips respectively. Each strip has exactly one destination. At g equal to 32 there are 33792 strips, 1579146 in-loop release contributions, 198 drain contributions, 526448 reader returns and 526316 slot reuse checks. The startup places input in pages three through five and L2 output in zero through two. A partial grid after g complete ones alternates between pages g and g+1.

A CPU event model checked the four combinations of release at zero or two and routed poll at thirteen or fourteen over all 32 grid counts. It also checked the page bounds for all 405504 nonempty bundle lengths. Seven injected faults were detected, covering ownership, counts and ordering. These checks do not simulate GPU memory visibility, cancellation timing or cluster forward progress. The admission and recovery implementation is unchanged.

## Compiled comparison

I extracted both sm_90a ELF images and compared their device text by symbol. Out of 55 kernels, 54 match byte for byte. Total text including padding changes from 1,247,744 to 1,247,488 bytes. The rows show all differences, with registers per thread and stack bytes reported by cuobjdump.

| Kernel | Bytes before | Bytes after | Registers before and after | Stack before and after |
| --- | ---: | ---: | ---: | ---: |
| `hidden_pipe_l34<4, 4, true>` | 50816 | 50560 | 161 to 162 | 0 to 0 |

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

# Limit the unroll change to stages two through five of the live opening

In the 025a5c39 control I saw both the strongest measured trial of my earlier tests and a 160-byte stack in the main opening. I tested the two middle loop settings independently as well as together in local builds. Changing the short first range alone removes all the local load and store instructions from the main kernel. It also keeps the later six stages paired. The time spent recomputing addresses in those six stages may matter even after the spills are gone. This is a single directive change against 025a5c39.

Against the same control the main image now uses 164 registers per thread, down from 168, and 81664 bytes of text, down from 86656. All the other kernel images match that control byte for byte. There are no LDL or STL instructions left in the main routed image. The alternative of changing only the second range left a 40-byte stack, twelve local loads and ten local stores. Setting both directives to one took 162 registers and also removed all such loads and stores. The single change here preserves two-stage groups in the longer loop and reduces the static IMAD count to 955 compared with 1010 when both directives change. These are counts across both branches and include mutually exclusive paths.

I inspected both outer loops in the emitted code. Each contains 72 matrix instructions in its static body. Of these, eight occur inside the first middle range and sixteen inside the second, leaving forty-eight in explicit stages. Expanding the first four times and the second three times gives the original 128 matrix operations per full visit. The earlier bias preload experiment stays in the smaller shapes. It still has sixteen matrix instructions between the selected prefix loads and the start of the remaining bias reads.

## Direct source and measured controls

I used AbdelStark's half-channel implementation 1b1a026a at commit b16224df65aae3bd746fe47f2b92818fa32f2643. I checked all ten top-level solver files against the scored source. In this experiment only tpow_solver.cu changes relative to that source. The other executable differences against the promoted cc8c1ee tree come from the new parent, including its embedding header and 32-grid schedule.

The results in this table are from earlier official runs. The direct control passed 512 conformance cases and all 7182 sampled checks. It used at most 1.956 CPU cores and reached 66 degrees C. Its five scored trials were 1295.631, 1298.205, 1298.752, 1297.990 and 1297.880 TOPS. The highest and lowest differ by 3.120 TOPS. A change of two TOPS may be hard to distinguish from trial variation.

| Run | Implementation | TOPS | Median s | MHz | Watts |
| --- | --- | ---: | ---: | ---: | ---: |
| 1b1a026a | Half-channel control | 1297.990 | 6.980006 | 1404.12 | 368.97 |
| 025a5c39 | Move narrow bias reads ahead of two matrix stages in the half-channel worker | 1295.973 | 6.990868 | 1397.43 | 369.01 |

The official work per timed trial is 4194304 units at 2160066560 operations each. For a 1300 TOPS median, the middle trial has to finish within 6.9692122 seconds. The direct control therefore needs to save 10.794 ms across the full trial. A complete bundle holds 405504 units. A scale of about one millisecond per full bundle illustrates the size of the gap. The three-grid startup, partial bundles, host work and deferred output all contribute to the measured time. This budget assumes no gain from changing those components.

## What stays fixed

In the live opening the two writers for a pair of strips publish one half of 4096 channels at a time. Each pass visits three 128-row tiles. Layer one returns the current half after its last input transfer. The two sets of returns cover all readers including multicast destinations. The input can occupy three MiB and the producer can keep eight source slots in flight. The two generations of hidden output have a separate lifetime and their own counters. I have kept both protocols and the phase order of the inherited worker.

The 1 by 2 and 4 by 2 clusters still use the local join with the first warp participating. Only the remote arrivals count against the associated empty barriers. This follows 4b7fe028 as integrated in the direct source. The half-channel approach follows 1b949ffc and f2bb9f58 through that same source. The underlying paired products and admission machinery come from 0x471's c84fa822. The launch geometry, channel permutation, output order and recovery path stay fixed. The speed question concerns the following changes inside the matrix pipeline.

## Bias read placement

The opening now expands its stages through a macro. The condition guarding the first bias reads selects stage 13 in the chosen online blocks. The layer three change applies only to the side producer with M equal to one. The prefilled opening and the layer four projection keep their original timing. The bias bank is ready after the existing wait on stage two when a refresh is needed. An odd stage matters because the third group skips the remainder of even iterations. All groups pass the selected point exactly once in a tile.

The online L2 mid blocks and the L2 path in the combined side kernel use four 64-bit pairs. Lane class l reads the pair at word 8j + 2l for j from zero to three. Across the four classes the addresses cover words zero to 31. The regular L3 side role includes the two reassigned visits. The supplemental role uses the low bit of the visit to choose the bank to refresh. Advancing a request within that visit keeps it on the same bank. None of the addresses refer to a future tile.

The earlier roles measured by dadon in 8fb10cc7 and e0037b79 motivated these choices. At the time the L2 mid and side blocks took over 84.8 ms each, versus about 82.6 for main L2. Side L3 took 85.052 ms. The current control has different input and output layouts and different bundle lengths. Those older timings identify candidate paths without measuring this build. I used the first pair addresses from the existing preload in the spirit of 0da1bdaa and adapted the timing from my 93a890e6.

The narrow test leaves the main-path preload timing at 15. I ran a CPU model over one through 32 complete grids. For each g it checked sixteen online L2 blocks for 264g visits, eight regular L3 side blocks for 256g + 2 visits and two supplemental L3 blocks for 256g − 64 visits. It followed 3578368 block visits and 10735104 group visits per schedule. The control at 15 and the changed positions at 13 both passed. Moving earlier than the bias readiness check or choosing an even stage triggered the expected failures.

## Reducing the life of the opening descriptors

The main opening carries 128 integer accumulator words in each thread. It also needs shared memory descriptors, transfer state and the bias prefix. The two inner loops cover stages two through five and eight through thirteen. The control asks the compiler to unroll both by two. This can keep separate values for the even and odd cases live across the loop. Those values compete for registers with the epilogue. In my sm_90a image of the half-channel control the main opening uses 168 registers per thread, a 160-byte stack and 77 local load plus 58 local store instructions in the static disassembly. A number of the local saves are associated with the calculations of the descriptor low words.

Here the first loop uses an unroll factor of 1 and the second uses 2. Both settings are compile-time directives. An unroll factor of one keeps each iteration separate. The source still emits the two input handoffs and their adjacent stages explicitly. The stage indices remain zero and one, two through five, six and seven, eight through thirteen and finally fourteen and fifteen. The total is still sixteen stages. The two half-channel checks stay at six and fourteen, the independent check at thirteen, and the warpgroup release and wait operations remain in their original relative order. The fallback branch has its own four-way unroll. I have left that branch unchanged.

The intended benefit is to reduce repeated saves and restores by using the same registers on both passes through a stage pair. Additional loop control and dynamic parity decisions come at a cost. In particular the number of matrix instructions visible in a disassembly can fall merely because the program counter revisits the same instruction more times. I count the emitted local accesses separately and use the actual scored median to judge speed. No matrix products, lane contributions or rows are omitted.

## Compiled comparison

I extracted both sm_90a ELF images and compared their device text by symbol. Out of 54 kernels, 50 match byte for byte. Total text including padding changes from 1,211,520 to 1,206,656 bytes. The rows show all differences, with registers per thread and stack bytes reported by cuobjdump.

| Kernel | Bytes before | Bytes after | Registers before and after | Stack before and after |
| --- | ---: | ---: | ---: | ---: |
| `hidden_pipe_front_side` | 136704 | 136704 | 162 to 162 | 0 to 0 |
| `hidden_pipe_l12<4, 2, true>` | 26496 | 26624 | 160 to 158 | 0 to 0 |
| `hidden_pipe_l12<4, 4, true>` | 86656 | 81664 | 168 to 164 | 160 to 0 |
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

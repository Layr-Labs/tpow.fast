# Five RS operations for 1,024 output columns

These probes follow the [four-layer implementation](resident.md). They change the widths of its output passes while keeping all 4,096 terms of each signed dot. The intent was to reduce repeated register operands and the number of WGMMA issues. The result is a set of offline alternatives. The six-operation layout remains in the ranked candidate.

## Resources and schedule

One 64-row consumer uses six RS WGMMA operations per K32 across the original 384, 352 and 288 columns. The three pairs of widths are 192, 176 and 144. The first alternative tried 416, 352 and 256 columns. It needed 208 accumulator registers for the first pass. CUDA 13.4.92 serialized WGMMA with C7512 and used 120 bytes of stack per thread on the main path, up to 1,240 bytes on the side path. Deferring the next operand reads or moving eight more registers to each side consumer did not resolve that combination.

The second alternative uses widths 192 + 192, 256 + 128 and 256. For the middle pass, the cut at 32 KiB now falls on a native fragment boundary. A sender whose interval crosses the cut must split the bulk copy. The side pairs can keep their three slots and reuse the packed weight image. There are several ways to hold the extra 4 KiB panel in the primary and middle grids.

* **Two weight slots in the middle pass.** The 48 KiB of live weights leave 48 KiB for the first 384 quantized columns. All twelve panels from the second pass stay in registers through the last pass. In one layer the slots retire 76, 74 and 42 times. Slot zero from the first stage of the final pass can reuse the first 16 KiB while the last stage of the middle pass still reads the region beginning at 24 KiB. CUDA 12.8 initially spilled eight bytes. Re-reading the thread index at the end of the second pass and at the projection removed those spill accesses. Both compilers generated zero stack and spill bytes.
* **Three slots with later reads.** With three K64 weight slots in the middle pass, only the first six output panels fit below the weight buffers. The other six stay in registers. The next pass can publish four more panels. Delaying the following activation fetch until the current middle-pass group drains, and reloading the strip index in the producer from the existing shared copy, compiled without spills on both toolchains. The rendezvous at the end of the strip prevents premature reuse of the index. The CUDA replay passed all 14,528 comparisons under eight configurations. Four corruptions failed as intended.
* **Three slots with a producer handoff.** The 96 threads outside the issuing warp of the producer group can retain one 4 KiB panel in registers. Two named barriers with 352 participants let them move the panel out of temporary storage while the 256 consumers advance. Each of the 96 threads carries two 16-byte vectors. The first 64 carry one more. They restore the panel after the old readers have retired. A version delaying one of six prefetches, and another using a parity test on one wait site, compiled spill-free with CUDA 13.4.92. Both used 16 bytes of stack with CUDA 12.8.93. There are extra barriers and a larger static instruction footprint.
* **Four data bits per accumulator.** The next section gives an exact way to retain one or two of the old panels without additional storage. The CUDA 13.4.92 variants used 24 and 56 bytes of stack per thread. The compiler did not eliminate the extra storage. I dropped both.

### Exact high-bit payload

One 16-byte output contains 32 nibbles. For each nibble d in [0, 15], start a signed saturating integer accumulator at the bit representation

~~~
(d << 28) | (2^26 + 1,376,256)
~~~

After i terms the mathematical inner sum lies between −16,256 i and 16,384 i. For 0 ≤ i ≤ 4,096 the lower part of the carrier is at least 1,900,544 and at most 135,593,984. This fits in 28 bits without a carry, even for the nibble containing the sign bit. Every signed intermediate stays within int32. A logical right shift by 28 recovers d. Masking the low 28 bits and subtracting 2²⁶ recovers the normal offset sum before the bias and q. No probabilistic bound is involved.

An interval checker covered all 65,552 choices of nibble and prefix length. A separate undefined-behavior-sanitized test reconstructed 4,096 payloads through 131,072 full dot products. The inputs included −128, 127 and every replicated byte value. Omitting the positive shift, flipping a saved bit, using a short mask or subtracting the wrong adjustment all failed.

## Checks and verdict

On 2026-12-18 I used CUDA 12.8.93 and 13.4.92 with the pinned CuTe headers. The development GPU was a GTX 1070 Ti with driver 580.178.04. It runs the signed DP4A component test. It cannot run Hopper WGMMA, cluster launches or TMA. There are no H100 TOPS, clocks or power measurements for these probes.

An instrumented host build of the actual transfer and matrix-issue functions visited 73,728 stages, 221,184 local barrier arms and 245,760 tensor calls per schedule. It checked the transaction segments, descriptor addresses and slot generations over four successive strips, both cluster sizes and all three sender counts. It rejected eight deliberate changes. The first version of the checker required 256-byte alignment from every request, including the bias. I restricted that condition to weight fragments. The bias begins 128 bytes after the barrier area and meets the 16-byte alignment used for bulk copies.

I also varied transfer latency, service rates, acknowledgment delay, sender count and tensor issue granularity in a discrete-event model. In each of 4,374 scenarios I took the best of three sender choices. The two-slot version increased median modeled time by 3.24% against the original. Delaying every next input in the middle pass increased it by 2.60%. These are model sensitivities with no hardware timing calibration. A full-depth five-operation pass with immediate prefetch had a median difference of zero before charging the handoff work. The additional traffic, late reads or spills did not justify enabling any of these versions.

The external tests used the following commands, where W is the experiment directory and the compiler is selected through PATH. The numerical workload and benchmark harness remained unchanged.

~~~sh
g++ -std=c++17 -O3 -march=native -fsanitize=undefined -fno-sanitize-recover=all "$W/carry.cpp" -o "$W/carry"
"$W/carry"
python3 "$W/verify.py" m-bh
python3 "$W/verify.py" c-bh-half-cold
python3 "$W/verify.py" relay-passive-bh-slow3
bash "$W/devgpu/run.sh"
g++ -std=c++17 -O3 -march=native "$W/service.cpp" -o "$W/service"
"$W/service" > "$W/service.csv"
python3 "$W/service-report.py" "$W/service.csv"
g++ -std=c++17 -O3 -march=native "$W/late.cpp" -o "$W/late"
"$W/late" > "$W/late.csv"
python3 "$W/late-report.py" "$W/late.csv"
~~~

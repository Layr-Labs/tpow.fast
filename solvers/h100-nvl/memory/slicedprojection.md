# Issuing the projection during conversion, 2026-12-20 UTC

## Reason for the change

Return to the [independent four-row worker](compactbandsresult.md)
after [the seven-row test](twovisitsresult.md). In the
last epilogue each lane has 128 dense accumulators. It converts
them in eight slices. Each slice produces four packed words per
lane. The result is a 64 by 256 input to a 64 by 32 projection
per warpgroup. The parent packs all eight slices before issuing
any of the eight projection operations. The 310 W trace in
[frontier.md](frontier.md) found the most expensive turn of the
four products here. Try to overlap between 100 and 300 cycles
of that turn with conversion, at most 0.15 percent over the four.

The first slice uses zero scale. All seven following slices add
to the same sixteen destinations. Give newly written inputs
their own warpgroup fence before use. The slices have different
registers which stay live until the closing wait for group zero.
All three warpgroups still execute all eight steps. The first
two wait for the projection weights before starting, while the
third writes the weights. Keep the 8 KiB reduction, refills,
stage dependencies and final addition in their original order.

## Static screening

Built 86 variations of the full 4 by 4 projection with CUDA
13.4.92, sm_90a and CUTLASS 3.9.2. The table shows instruction
positions relative to the first of the 128 quantizing IMADs.
The first and last columns of positions refer to the eight
64 by 32 by 32 signed saturating tensor instructions. The
last column counts separate warpgroup arrival instructions
in this section. All of these examples have a single final
dependency wait.

| Probe | Slice counts | First | Last | Wait | Registers | Spill store + load bytes | Arrivals |
|---|---|---:|---:|---:|---:|---:|---:|
| g2375 | 8 | 252 | 275 | 276 | 168 | 0 | 1 |
| j2773 | 4+4 | 133 | 275 | 276 | 168 | 0 | 2 |
| j2789 | 6+2 | 193 | 276 | 277 | 168 | 8 | 2 |
| j2837 | 2+2+2+2 | 74 | 277 | 278 | 167 | 0 | 4 |
| j2845 | eight singles | 44 | 319 | 320 | 167 | 0 | 8 |
| j2855 | 5+3 | 163 | 275 | 276 | 168 | 0 | 2 |

Reject j2789 for spilling. Eight single slices needed thirteen
moves between the first and eighth issues and the closing wait
moved by 44 instructions. An earlier wait on the weight producer
could also force the compiler to serialize the tensor operations.
For j2837 both CUDA 12.8.93 and 13.4.92 showed one wait for each
of the six projection kernels and kept the other 25 kernel bodies
unchanged. The full-grid kernels had no same-parity input pairs
in the 128 quantizing IMADs. CUDA 12.8 reported the same six
C7519 insertions as the parent. CUDA 13.4 reported none.

Starting the first two slices early can expose a longer wait
for weights. A discrete event model of instruction positions
with a shared pipe serving each of the 24 small products in
16 cycles tested 640 combinations. It varied the separation
of the three groups from 0 to 512 cycles, the scalar issue
cost from 1 to 4, extra cost per fence from 0 to 32, weight
availability from 128 cycles before to 256 after the last
group starts, and queue depth from 4 to 8. This is a
sensitivity check on the scheduling choice. It omits cache
misses, variable latencies and exact warp scheduling. Relative
to g2375 the model gave an earlier finish in 332 cases for
j2837, only 102 for singles and 490 for j2855. The latter
keeps the first 80 conversions ahead of the first projection
and finishes the remaining 48 while the first five are in
flight. Test that choice together with layout selection.

## CPU checks

For j2837 the tests matched 512 complete outputs, eight smaller
digests, six activation prefixes and three additional Rust cases.
The stream replay covered 811,008 schedules and rejected ten
faults. The ordinary and projection dependency checks passed
with 64,438,272 transfer requests, 368,640 descriptor pairs and
98,304 masks. Fifteen transfer faults and four cycle controls
were rejected.

An additional check compiles the conversion and issue sequence
for the host. It maps all 384 threads and sixteen input tiles
under identity and shuffled channel orders, with random and
signed boundary accumulators. It checks all four operand
words per step, all sixteen destinations, scale flags,
descriptor addresses, the arrival before register use, producer
waits, commit and final wait. It applies the worker's W5 packer
and a scalar dot product from the decoded bytes. After the
shared reduction layout is inverted, compare every cumulative
partial against a direct dot in original channel order. The
checks covered 3,145,728 packed inputs, 100,663,296 signed
products, 393,216 partial sums and 2,359,296 input and
destination register references. Seven deliberate errors
failed, including incorrect source order, projection bytes,
bias, descriptor, missing producer wait, missing fence and
incorrect slab index. The test models the tensor operation
and asynchronous arrival rules on the CPU. It cannot certify
device scheduling.

## Reproduction in the development directory

```bash
python3 j2773gen.py
python3 j2853.py
for a in j{2773..2780} j{2781..2852..2} j{2853..2894};do bash jprobe.sh "$a" 13;done
python3 jscan.py single/projj2???-13/asm
python3 jsim.py
for a in j2773 j2774 j2813 j2821 j2829 j2837 j2855 j2856 j2867 j2869;do bash a4hprobe.sh "$a" 13;done
for a in j2855 j2829 j2867 j2869;do bash a4hprobe.sh "$a" 12;done
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/j2837" sm_90a "$v/v12/j2837-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/j2837-art/build.sh" rf129
python3 jverify.py j2837
bash jclose.sh j2837
bash gmath.sh j2837
bash gcheck.sh j2837
bash ugraph.sh j2837
python3 sstreamgen.py j2837
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -Ipower -Ij2837 -Ihdiag -fopenmp -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all j2837stream.cpp -o j2837stream
./j2837stream
```

The generated stream test also checked the input-ready event
before the initial projection. All tests ran on CPU or with the
offline CUDA compiler. No GPU, driver or hardware score, clock,
power, spread, temperature or CPU usage results for these probes.

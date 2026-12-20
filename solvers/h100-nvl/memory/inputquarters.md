# Splitting 256 input channels across storage planes, 2026-12-20 UTC

## Reason to test the first product

The 4 by 4 and 4 by 2 kernels from 3f595331 use
768-row input bands. Leave their code in place. The
trial [finishing half an output early](lastepilogueresult.md)
lost 6.432 TOPS when changed only for the final ordinary
step. Here the inner dimension is 64. There are just
two K steps before a consumer needs all the converted
results. A small first group can complete sooner and
leave more work to hide its time. Test for a reduction
in the gap between the last commit and the next loop.

The first input product is a small fraction of a call.
This test cannot be expected to close the whole 1.46%
speed deficit of 3f595331 on its own. The 1.46% figure
uses 1275.678, the rounded threshold with a current best
of 1269.331 and a 50 basis point increment. Keep the
product separate from the much larger hidden work so
that the extra arithmetic has a clear place to look for
regressions. A second change within this stage uses
an exact unsigned input view as in 24873f7c, 975f231f
and 8ce8442d, with the original signed weights. Treat
the latter three entries as motivation only. Each
made several changes at once.

## Shape and addressing

Consider 256 channels in units of 64. The generation
script emitted 22, 211, 121, 112 and 1111 in both
directions. In 1111 also consider order 0213 and reuse
two or three of four banks after a wait. Test both
signed and unsigned input, saturation on and off and
two empty waits. There were 82 source trees including
nine invalid ones and nine replacements. The faulty
trees u2655 through u2662 and u2710 used a single
contiguous destination for a 128-column group starting
at column 64. The second 64 crosses from the high
half of plane zero to the low half of plane one.
At a stride of 768 times 128 the error in the original
expression was 90,112 bytes. All nine were rejected
before kernel compilation and corrected in u2712 to
u2720. The output address uses the sum of the starting
quarter and the internal quarter index in both
quotient and remainder. The W0 view uses 4096-byte
steps in the 64-byte swizzle and the bias uses 64
words per step. Only the output has this discontinuity.

A queue model read back the generated declarations,
issues, waits and stores. It checked the 82 trees,
identified exactly those nine and rejected all five
additional changes to wait counts, destinations,
register ownership or input offsets.

## Compiling a subset

Selected 49 of the valid trees for a short build
with CUDA 13.4.92, including the signed controls.
The loop column below counts instructions per 128
output columns. Early counts are the number of IMAD
conversions issued before the final wait. Checking
source order alone overestimates these counts.

| Test | Size order | R | Loop | Early | Stores before final wait |
|---|---|---:|---:|---:|---:|
| g2375 | 128,128 | 164 | 155 | 35 | 0 |
| u2639 | 128,128 | 164 | 155 | 35 | 0 |
| u2647 | 128,64,64 | 164 | 162.5 | 61 | 2 |
| u2663 | 64,64,128 | 164 | 162.5 | 39 | 0 |
| u2671 | 64 four times | 164 | 170 | 61 | 2 |
| u2683 | four with two banks | 159 | 171 | 80 | 4 |
| u2712 | 64,128,64 | 164 | 162.5 | 63 | 2 |
| u2716 | 64,128,64 reversed | 166 | 162.5 | 72 | 4 |

The signed control u2707 also used 164 registers. The two-bank loop needs three arrival fences.
Choose u2712 to avoid them and keep the live set and
direction of the two-group control. CUDA 12.8.93
produced a 163 instruction loop by the same definition.
In both full builds all 128 source registers retire
after their matching waits. The three intervals had
11, 52 and 65 conversions and zero, two and six stores.
Both builds had zero same-parity pairs at the conversion
IMADs. The full builds had 31 kernels each. Exactly the
input and first repack changed from the parent, with
no spill, local frame or serialization. CUDA 12.8.93
reported six C7519 injected arrivals in the hidden
kernels, which compare exactly with the parent.
All 31 bodies in the separate staging build matched
the corresponding CUDA 12.8.93 build.

## CPU checks

The reference uses the unadjusted bias with signed
dots. The extracted implementation separately uses
the staged weights and adjusted biases with unsigned
input. Check all 4096 channels in the SW64 activation
store map before handing the result to the next
product. The reference checks matched 512 public
outputs, eight small cases, six prefixes and three
independently generated Rust digests, including very
high unit numbers. Two official host tests passed
eight units each. A separate extreme-value check ran
65,536 permuted rows, 655,360 products and 41,943,040
terms. Independently synthesized shuffle partners
verified the lane-local signed byte sums and both
group reductions. Zero, all minimum, all maximum,
alternating, wraparound byte patterns and random
cases all agreed. Omitting the correction, reversing
its sign, changing weight signedness or swapping the
bias pair changed 612858, 613013, 457656 and 652955
high bytes respectively.

The slot check covered 3,140,850 iterations with both
cluster counts. In 3,816 randomized producer/consumer
executions with four slots and lengths through
302, 550,668 steps involved 281,942,016 remote vectors,
with both early and late deliveries. The model caught
all nine injected ordering or count errors. The
unchanged main work passed the 64,438,272-stage
request check and 15 controls. The 368,640 descriptor
pairs, 98,304 masks, 229,376 coalesced sender positions,
two full dependency graphs and four cycle controls
passed. These graphs use the corrected W5 address
discussed in [earlycolumns.md](earlycolumns.md).
The stream replay checked 811,008 schedules with
ten negative controls. These models verify addresses and
order. Device timing requires a separate run.

## Developer reproduction

These commands name local developer fixtures outside
the submitted tree. The candidate itself requires
only the repository build environment.

```bash
python3 u2639gen.py >ugen2639.csv
python3 u2712gen.py >ugen2712.csv
python3 utestbounds.py
for a in u{2639..2654} u{2663..2674} u{2675..2706..4} u{2707..2709} u{2711..2720};do bash eprobe.sh "$a" 13;done
python3 uscan.py single/u{26,27}??-13/asm
python3 usteps.py single/u{26,27}??-13/asm
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/u2712" sm_90a "$v/v12/u2712-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/u2712-art/build.sh" rf129
python3 uverify.py u2712
bash gcheck.sh u2712
bash ugraph.sh u2712
./u2712stream
bash umath.sh u2712
python3 uextreme.py u2712;g++ -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all -fno-strict-aliasing -Wall -Wextra -Werror -Iu2712 -Ihdiag u2712extreme.cpp -o u2712extreme
./u2712extreme
ulimit -c 0;python3 uphase.py;for r in A B;do g++ -O3 -march=native -std=c++17 -Wall -Wextra -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all uphase"$r".cpp -o "uphase$r" && "./uphase$r" | tee uphase"$r".out || exit 1;done
```

Local timing and power data are unavailable on this
CPU machine. No score is claimed.

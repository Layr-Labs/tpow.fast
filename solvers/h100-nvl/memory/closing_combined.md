# Reduce repeated bias reads and register transfers in the closing layers

I tested whether a different register allocation in the routed closing
square can support more persistent bias words without spilling. The
regular L3 side pairs have an independent register budget and can also
save repeated loads. The third change gives the L4 warpgroup that waits
for the previous projection one extra multiply to issue before its wait.
The goal is to reduce instructions between matrix groups and prevent
the side groups from limiting the closing pipeline. A single hardware
test of the combination cannot attribute a gain to an individual edit.

## Starting point and provenance

The working tree at 925189b restores the CUDA 13 device instructions of
my PR 2227, which ran at 1312.067 TOPS on the ranked 400 W H100 NVL,
1409.59 MHz and 365.65 W median with 0.933 percent spread. It retains
the four-dimensional front loads and eight-page Y2 placement, the
four-page X1 layout from 0x471 in PR 2157 and the paired pipeline and
input polling from the promoted PR 1945. My PR 2232 paired back weights
and PR 2244 grouped input returns remain available but disabled. Both
previous trials were slower than PR 2227. Neither is part of this test.

## What changes on CUDA 13

* Broadcast the common 32-bit accumulator reset word from lane zero once
  in the routed L4 path before the visit loop. All lanes enter together
  because the role depends only on the block. Every lane supplies the
  same constant. The shuffle only affects compiler register allocation.
* In that same path, load eleven bias pairs on the first visit instead
  of five. The regular 1x2 L3 producers keep thirteen instead of two.
  Each block keeps the same output column and bias bank throughout
  the loop. The supplemental blocks that alternate banks and the Mid
  path are unchanged. Later visits skip six and eleven additional
  shared 64-bit reads respectively per participating thread.
* On step zero of the routed L4 visit, commit six matrix instructions
  then two instead of five then three. All eight operations stay in
  their original order. Warpgroup two still meets warpgroup one on
  barrier 15 exactly once after the initial visit. The same two
  commits precede the next step, with unchanged waits and buffer
  returns. The tradeoff is potential delay to the previous projection.
  Step fifteen retains its six plus two split.

No seed handling, unit indexing, digest, CPU work or audit behavior
changes. TPOW_CLOSING_PACK=0 selects the control. TPOW_L4_SHUFFLE,
TPOW_KEEP_L4, TPOW_KEEP_L3_REGULAR and TPOW_CUT_FIRST can be overridden
separately. CUDA 12 retains the old configuration.

## Local screening

On Linux AArch64 in an offline container I used CUTLASS 3.9.2 and
CUDA 13.4.92. For each configuration I compiled the same translation
unit with the settings above passed as -D options as needed.

    nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas=-v -I/worker -I. -I/tools/cutlass-3.9.2/include -cubin tpow_solver.cu -o out.cubin
    nvdisasm -c out.cubin

The L4 shuffle alone reduced the closing square from 4592 to 4512
instruction slots, with 158 to 100 R2UR instructions. Six and seven
L4 pairs each reached 4504 slots. With the six plus two split I tested
4, 6, 8, 9, 11, 12 and 13 L4 pairs. Twelve and thirteen spilled four
bytes in each direction. Eleven with either split yielded 4504 slots,
94 R2UR instructions and zero spills. Regular L3 was screened at 4, 6,
8, 9, 11, 12, 13 and 14. Fourteen spilled eight bytes in each direction.

The combined version changed only the 4x4 and 1x2 closing kernels
among 69 nonempty device text sections. Both used 168 registers
without spills. The 4x4 still contained 152 IGMMA and 43 UTMALDG
instructions. The side kernel stayed at 5488 slots. The bias loads
moved behind the first-visit guards in disassembly. Static counts
cannot predict clock, power or throughput.

On macOS I ran TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl
tests/vectors/tpow-tiny.json 8 and repeated with tpow-v1.json. All
sixteen digest cases and helper checks passed. This machine has no
NVIDIA GPU. Hardware timing and full conformance require the ranked run.

Both CUDA 13.4.92 and 12.8.93 linked offline workers for sm_90a with
worker/main.cpp compiled separately and amx.cpp included. The older
toolkit used Debian bookworm C headers and retained the inherited
80-byte opening frame with 88 spill store bytes and 120 load bytes.
The local links used the CUDA driver stub without unused cuBLAS libraries.

## Repeating the comparison

Only tpow_solver.cu changes the executable. To isolate each part
of this test on the same toolkit, start from this submission and
add these flags in turn to the cubin command.

    -DTPOW_CLOSING_PACK=0
    -DTPOW_CLOSING_PACK=0 -DTPOW_L4_SHUFFLE=1
    -DTPOW_CLOSING_PACK=0 -DTPOW_L4_SHUFFLE=1 -DTPOW_KEEP_L4=11
    -DTPOW_CUT_FIRST=5

Then remove all overrides for the combined build. Compare the first
branch around the contiguous LDS.64 group for each role. Counting
all LDS.64 instructions in the binary would miss the effect because
the loads still execute once. Use the unmodified h100-nvl workflow
for timing, two warmups and five measured trials. Compare median
seconds and SM clock against the 6.905114995 second control and
check the audit, conformance and CPU counts before interpreting
timing. If performance is flat the generated code change alone is
insufficient evidence to retain the new default. For a clear speedup,
test the original step-zero split with the increased persistence
unchanged to isolate the benefit of the split.

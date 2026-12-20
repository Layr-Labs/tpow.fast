# Constant operands for repeated 256-wide transfers

## Scope and controls, 2026-12-19 UTC

The fastest scored December 19 worker when I started this sweep was
[84da8b30](https://github.com/Layr-Labs/tpow.fast/actions/runs/50528707920),
1259.162 TOPS. Its public note describes preserving the K32
shuffles while using the common 0,1,2,3 order across all three
warpgroups. The submitted source puts both the initial shuffle
expressions and their use under TPOW_K32_STAGGER, disabled in
this build. The public note on the later cancelled 9f669099
discusses decoupling these controls. The pending ae9f95ac by
0xChqrles reports multicast mask hoisting. Separate those two
addressing questions from each other. Keep s207's transfer order,
packed data, fused epilogues and half-width input multiply.

Hypothesis recorded before each series. Reduce redundant address
and predicate work without changing a numerical operation, a
barrier or the number of transfers. The full loop includes the
branches in and out of the copy path, including those before the
first matrix operation and after the last. I used the shortest
backward branch spanning all 32 IGMMA.64x256 instructions. Count
the branch target through the branch itself, and scale a 16-op
unroll to the same four stages. This is a static code comparison.
Warp roles take different paths and a wait can execute more than
once, so the counts cannot be interpreted as runtime or cycles.

| CUDA 13.4.92, 2 by 8 full | Ordinary slots | Projection slots |
|---|---:|---:|
| 84da8b30, same source and flags | 693 | 722 |
| s207, regular two-row request helper | 559 | 645 |
| d365, turn on both shuffles and group-dependent term order | 542 | 631 |
| d366, four term addresses per operand without an explicit broadcast | 559 | 645 |
| d369, explicit broadcasts in fixed K order | 541 | 632 |
| d372, include both halves of a stage | 529 | 640 |
| d374, include both stages for one half instead | 533 | 625 |
| d388, unroll two, scaled | 664 | 856 |
| c403, d372 plus uniform multicast masks | 487 | 580 |

The c403 pair also lowered total padded kernel sizes to 1280 and
1480 native slots respectively. The 2 by 4 counts inside the loop
match both results. The 1 by 2 path also uses the new descriptor
arithmetic but has different transfer logic, 655 and 703 slots.

## What worked in the compiler

d365 through d401 varied the broadcast, operand, panel, stage,
and loop unroll independently. d371 duplicated an existing case
and was skipped. The d372 expressions start with the actual base
of the dynamically allocated storage. For each of the two operands,
keep eight low words for the two panels and four k=32 terms each.
Add the stage in units of sixteen bytes and join the existing high
word at issue. Both operands use shared memory. The row group is
uniform in each warp. Each warp has the same weights throughout
that stage. Projection still consumes the panels in reverse order.
On 13.4, both the parent and d369 have only one native SHFL before
the main IGMMA. The source broadcasts influence register choice
even when the optimizer recognizes a value is already uniform.

d373 and d377 through d383 attempted still more precomputation,
including complete 64-bit addresses. They spilled at least 264
bytes per thread summed across loads and stores in the main
ordinary kernel. Unroll two lost on total loop size and d388
also incurred a spill in the projection. Unroll eight was
rejected for spills. Compare the whole loop before deciding
that a shorter distance from first to last IGMMA is useful.

c402 through c431 compared a ballot to select lanes for the
two multicast masks, broadcasts, equivalent integer formulas
and a pair selector with alternative code for the two pointer
updates. d372 has constant uint16_t masks outside the loop in
the CUDA source, but regenerates shifts in the producer sections.
The explicit lane-zero broadcasts in c403 remove that repeated
work. The ballot control c402 had 499 and 593 slots. Direct
address calculation in 256-column units alone did not save
enough to adopt. h432 through h455 computed the next request
using the current turn even across a wrap, where request 16
repeats the K panels from 14 on a new X row. This included a
packed nibble permutation. All 24 passed an exhaustive request
comparison. None improved the full ordinary loop over c403.

## Validation

CPU-only Broadwell x86-64, GCC 13.3.0, CUTLASS 3.9.2, sm_90a.
The local probes retain the actual kernel and its headers up to
the closing brace, instantiate the desired templates and use the
same options for both toolkits. Working directories and build
outputs for these commands were outside the repository.

```bash
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$kit/worker" -I . \
  -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" \
  --expt-relaxed-constexpr -Xptxas=-v --cubin "$dst/mini.cu" -o "$dst/kernel"
cuobjdump -sass "$dst/kernel"
python3 loop.py -a single/c403-13/asm head/c403-13/asm
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/c403" sm_90a "$v/v12/c403-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/c403-art/build.sh" rf129
bash seqcheck.sh c403
bash seqnext.sh h{432..455}
python3 descgen.py c403
g++ -std=c++17 -Wall -Wextra -Werror -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all -Ic403 checkdesc_c403.cpp -o checkdesc
./checkdesc
bash embmath.sh c403
```

The two linked builds have 22 kernels and no stack or local
memory, using 167 registers on 2 by 8 ordinary and 162 on
projection. The projection notices from CUDA 12.8.93 number six
as in the parent. There are none on 13.4.92. The 12.8 c403 loop
counts are 504 and 602 on 2 by 8.

The direct checker extracts the descriptor assignments and the
two argument expressions from the candidate. Treat the shuffle
as broadcasting the uniform value. Compare against addresses
using the packed X vectors and the W wire layout at every
1024-byte-aligned base fitting two stages and the auxiliary
space in the descriptor address range. All 368640 pairs
matched for both consume orders, three warpgroup IDs, every
thread and both stages. All 98304 X and W mask pairs matched a
lane enumeration and had exactly the sender in their intersection.
Each scheduler check compared 950272 requests. The CPU arithmetic
check passed eight prescribed digests, six activation prefixes,
three additional Rust digests including the last valid unit with
bounds and undefined behavior checks, then all 512 reference
digests with the optimized host executable.

**Verdict** Keep c403 for subsequent experiments. Reject the
larger tables, short unroll, extra address logic and ballot. No
GPU, driver, runtime, power, clock, spread or TOPS result for
these variants. Device synchronization and performance remain
unverified.

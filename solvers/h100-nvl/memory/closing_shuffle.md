# Closing register assignment study, 2026-12-25

This is a compiler experiment only, independent of the X1 timing run.
No implementation in this note was included in PR 2244.

## Reproduction

Start from 9f432c9 or 5ec84d0. In the closing L4 branch directly after
the empty assembly that takes rkoff with kUseGprKoffH1, before the first
initialization of next[128], add only this instruction.

```cpp
if constexpr (kRouted) asm volatile("shfl.sync.idx.b32 %0, %1, 0, 31, 0xffffffff;" : "=r"(rkoff) : "r"(kOffset));
```

The branch selecting L4 is uniform within the block. The source is the
same compile-time offset in every lane. One full-warp shuffle outside
the visit loop changes how the compiler represents this value. It
neither changes the offset nor requires a bias correction. This is a
compiler-specific observation. Any repeat should first check code
generation on the actual toolkit.

In the same offline AArch64 container used for the producer study I
compiled the following from copies of the solver sources. CUTLASS
was 3.9.2 and the compiler was CUDA 13.4.92.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr -Xptxas=-v -I/worker -I. -I/tools/cutlass-3.9.2/include -cubin tpow_solver.cu -o out.cubin
nvdisasm -c out.cubin
```

Compare the nonempty .text sections by SHA-256 after normalizing
the file-specific namespace in their names. For both source bases
the single-line edit changed only the 4x4 hidden_pipe_l34 kernel
out of 69 sections. The two experimental L34 sections were identical.
The section went from 4592 to 4512 slots and R2UR instructions fell
from 158 to 100. The static counts of IGMMA, UTMALDG, WARPGROUP.DEPBAR
and REDG stayed at 152, 43, 31 and 11. Both versions needed 168
registers and 16 barriers with zero stack or spills. Many instructions
moved to the uniform datapath. Static counts cannot establish how many
cycles are saved or whether power falls.

## Alternatives and limitations

The original idea was to initialize two words at a time from the same
seed with mul.wide.u32. The two arithmetic identities were checked
at compile time.

    0x00a04000 * 0x43e4d7aa = 0x002a8000002a8000
    0x00a04000 * 0x0466258b = 0x0002c0f10042c000

That version changed the odd head start to 0x02c0f1 and relied on the
corresponding existing bias correction. With a constant seed, the
compiler reduced the products to moves and the closing section stayed
at 4592 slots. With a shuffle it emitted only one wide product of each
kind, followed by ordinary moves. The closing section shrank to 4512
slots, which the shuffle alone matched while preserving the original
arithmetic. The paired version also changed other head and bias kernels.
Discard the more complex version.

Extending the shuffle to the routed opening and L3 too grew the
opening square from 4264 to 4632 slots and caused a 72-byte frame
with 220 bytes of spill stores and 240 of loads. Discard that extension.

A separate research idea was to let the two sets of X readers return
credits independently for even phases in the opening square. A host
mask enumeration suggested 116 arrivals per even phase instead of 80.
It would add 22.5 percent more arrivals across both phases and change
the synchronization protocol. Leave that idea for a separate study.

The L4-only shuffle is the candidate worth isolating in a future
hardware test. There is no measured GPU speed or correctness result
for the shuffle here.

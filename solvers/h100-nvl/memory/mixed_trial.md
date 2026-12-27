# Rotated L2 edge stores, 2026-12-27

[Mixed tile design](front_budget.md) and [standalone test](../mixed_trial.cuh)
on control 56df9a2. The full design would reduce the steady requested
operand volume in the edge from 15104 to 14336 KiB under the stated
multicast assumptions. First check whether twelve transposed blocks can
write the same output layout in the 168-register budget. The other four
blocks keep an ordinary product. No change to the ranked worker.

## Mapping

Both kernels use three warpgroups per block and 128 accumulators per
thread. For the rotated product the left operand is W. Physical W rows
i and i+8 within each warp carry the two output channels at packed
positions 2i and 2i+1 for i from 0 to 7. Apply wire::logical before
selecting W and bias. The resulting four bytes from a pair of channels
and a pair of activation rows pack into two 16-bit elements, one per
activation row. Keep the ordinary positive offset and subtract it in
the folded bias. Unsigned 32-bit multiplication and addition deliver
the same high byte as SPEC section 3.2.

Use [PTX stmatrix](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#warp-level-matrix-store-instruction-stmatrix)
with x4, trans, m8n8 and b16. In each register of lane 4h+t the two
elements start at row h and columns 2t and 2t+1. After transposition
they go to those two rows and column h. For matrix j, lanes 8j through
8j+7 supply the eight aligned row addresses. Each warp contributes
16 bytes per row. The address includes the 64-byte wire swizzle.
After all three warpgroups retire their last shared operand, reuse
48 KiB of the 56 KiB panel for the transpose. A block barrier protects
the following vector reads. Eight 128-bit global stores per thread
deliver whole sectors to the CUDA 13 Y2 strip-zero placement, using
the default mask and a fixed zero page parity bit.

## Checks performed

On Apple silicon, the following compared independently computed signed
K=4096 reference dots against a host simulation of every accumulator,
the matrix-store mapping and the control stores. All three inputs
passed for both paths, 786432 output bytes per input, including a check
for writes outside those bytes in the 96 MiB output allocation.

    cd solvers/h100-nvl
    clang++ -O3 -Wall -Wextra -Werror -std=c++17 -x c++ mixed_trial.cuh -o /tmp/mixed-host
    for s in 123456789 7 4294967295; do /tmp/mixed-host "$s" || exit 1; done

Offline AArch64 Linux builds in Colima, with CUDA and CUTLASS mounted
under /tools and the same working directory, also linked successfully.

    /tools/cuda/bin/nvcc -O3 -arch=sm_90a -std=c++17 --expt-relaxed-constexpr -I/tools/cutlass-3.9.2/include -Xptxas=-v -x cu mixed_trial.cuh -o /tmp/b -L/tools/cuda/lib
    /tools/cuda/bin/nvcc -O3 -arch=sm_90a -std=c++17 --expt-relaxed-constexpr -I/tools/cutlass-3.9.2/include -x cu mixed_trial.cuh -cubin -o /tmp/b.cubin
    /tools/cuda/bin/nvdisasm -c /tmp/b.cubin
    dpkg-deb -x /tools/bookworm.deb /tmp/book
    /tools/cuda128/bin/nvcc -O3 -arch=sm_90a -std=c++17 --expt-relaxed-constexpr -I/tools/cutlass-3.9.2/include -I/tmp/book/usr/include/aarch64-linux-gnu -I/tmp/book/usr/include -Xptxas=-v -x cu mixed_trial.cuh -o /tmp/cu12 -L/tools/cuda128/lib

A flat 128-word accumulator generated a 512-byte stack frame and
C7514/C7517 on CUDA 13.4.92. Splitting the accumulator into eight
groups of sixteen fixed the serialization. Final builds with 13.4.92
and 12.8.93 both used 166 registers, one barrier, zero stack and zero
spill bytes in each kernel. CUDA 13 disassembly had four signed INT8
IGMMA instructions per wait and eight STG.E.128 per epilogue in each
kernel. The rotated path had eight STSM.16.MT88.4 instructions.

## Verdict

The isolated store passed the host and compiler checks. Device correctness
and performance remain inconclusive. There was no GPU on this machine.
On an H100 build with the local CUDA paths and run the CUDA executable
under compute-sanitizer first. It checks both results against the CPU
before timing repeated pairs of launches in alternating order.

This diagnostic stages 128-byte swizzled panels with cooperative loads.
It does not exercise TMA multicast, retained panels, real page placement,
cross-block credits or persistent visits. Its edge timings cannot measure
the proposed traffic savings. Integrating the new channel order into the
timed packer, testing current X and W layouts and proving the last slot
can be held through the transpose without starving the next visit are
still required. No H100 timing or promotion claim.

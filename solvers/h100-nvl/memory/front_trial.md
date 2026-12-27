# Smaller opening tiles, 2026-12-27

Starting from 56df9a2. See the [visit budget](front_budget.md).
We want to use both embedding warpgroups for extra L1 or L2 work
between publications. Test the input ring and the helper separately
before testing whether the registers fit in one kernel.

## Worker switch

The normal build continues to use eight X0 slots. Compile with
-DTPOW_FRONT_X0_SLOTS=4 to exercise only the smaller online X0 ring.
It frees 32768 bytes inside the allocated area without changing the
kernel's total allocation. Use the default release protocol. The old
half-posts override requires eight slots. There is no new work or
change in unit ordering behind this switch.

I linked the worker with each ring size in Linux AArch64 using CUDA
13.4.92 and CUTLASS 3.9.2. Compiled worker/main.cpp separately.
The local toolkit lacks the unused cuBLAS libraries, so the offline
link omitted those two flags. Both builds used 168 registers, nine
barriers, zero stack and zero spill bytes in hidden_pipe_front_side.

    /tools/cuda/bin/nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -c /repo/worker/main.cpp -o /tmp/main.o
    for n in 4 8; do
        /tools/cuda/bin/nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -I. -I/tools/cutlass-3.9.2/include -I/tools/cutlass-3.9.2/tools/util/include --expt-relaxed-constexpr -Xptxas=-v -DTPOW_FRONT_X0_SLOTS=$n /tmp/main.o amx.cpp tpow_solver.cu -L/tools/cuda/lib -o /tmp/worker$n || exit 1
    done

Both Mac host vector commands passed outside bubblewrap. These exercise
the common helpers only. From the repository root run

    TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
    TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8

## Whole-dot helper

[Standalone program](../front_trial.cuh). Two CTAs own half the channels
each. Two 64-row warpgroups per CTA issue signed WGMMA with a common
weight panel. Each of 64 stages transfers K64 by TMA with a 64-byte
swizzle. While the current stage is in use, issue the other. Both
groups retire their reads before either buffer can be overwritten.
Use named barrier 6 to avoid the embedding producer's barrier 3.
The final store applies the folded bias correction to the complete
dot once. The prototype uses contiguous row-major input and transposed
weight rows. The real worker needs a bridge to its paired maps, a Y2
scatter and independent flow control for the extra strips.

The C++ check visits each of 524288 output locations exactly once
for each schedule, verifies shared vector bounds, checks 524288 full
K4096 reference products and bias corrections, and simulates two
writers and two readers over 64 randomized full-bundle schedules per
ring size. It abstracts the two readers as retiring three inputs each
at a time. It does not model the GPU memory ordering or reader delays.

## Reproduce the three diagnostics

Run from solvers/h100-nvl. The files are compiled explicitly and have
no effect on the ranked build. On macOS the three Clang builds passed.
The Linux AArch64 container also passed all three under GCC address
and undefined behavior sanitizers.

    for name in front mixed projection; do
        clang++ -O3 -Wall -Wextra -Werror -std=c++17 -x c++ "${name}_trial.cuh" -o "/tmp/$name" && "/tmp/$name" || exit 1
    done

    for name in front mixed projection; do
        g++ -O2 -Wall -Wextra -std=c++17 -fsanitize=undefined,address -fno-omit-frame-pointer -x c++ "${name}_trial.cuh" -o "/tmp/$name" || exit 1
        UBSAN_OPTIONS=halt_on_error=1 ASAN_OPTIONS=abort_on_error=1 "/tmp/$name" || exit 1
    done

Linux build with the toolkit at /tools/cuda. For CUDA 12.8.93 use
/tools/cuda128 and add the Bookworm include flags in [mixed_trial.md](mixed_trial.md).

    for name in front mixed projection; do
        /tools/cuda/bin/nvcc -std=c++17 -O3 -arch=sm_90a -I/tools/cutlass-3.9.2/include -Xptxas=-v --expt-relaxed-constexpr -x cu "${name}_trial.cuh" -L/tools/cuda/lib -L/tools/cuda/lib/stubs -lcuda -o "/tmp/$name-gpu" || exit 1
    done

Both toolkit versions linked all three. The 13-visit helper uses
106 registers and the 12-visit helper uses 122. Neither spills in
isolation. The CUDA executable compares all bytes to the host
reference and reports per-width elapsed cycles after a warmup.
There is no GPU in this Mac. No device validation, throughput,
power, driver telemetry or new ranking is available. On H100 run
each CUDA executable separately under memcheck and synccheck and
then without instrumentation. A standalone tile time cannot account
for concurrent embedding, digest processing or regular reader waits.

## Combined register pressure

In a disposable copy I inlined the helper inside the existing opening
kernel at the end of the final publication of each regular visit.
The input pair kernels kept their input and digest duties. This is
strictly a compiler experiment. The constant symbols below have no
runtime bindings, the auxiliary tiles are independent of the worker,
and the actual strip assignment and handoffs are absent. Never run
or submit this probe.

Under CUDA 13.4.92 both schedules used 168 registers and nine barriers.
Both spilled eight bytes per thread in each direction with the default
row formula. Using the simplified strip calculation from [PR 2263](side_w2.md)
without changing W2 reads reduced this to four. Reading the helper's
thread index again, recalculating the column from the block index,
disabling the store cache hint and exposing the constant embedding
loop bound each failed to remove the remaining spill in separate
13-visit probes. Partially unrolling the accumulator fence and store
loops produced a 512-byte local frame and C7518. Reject that variant.

Moving the helper barrier initialization and trying an earlier
output acquisition also failed to eliminate the spill. Unrolling
both output panels increased local traffic and triggered C7518.
Two preliminary builds omitted the helper due to an insertion
error. I discarded those results, checked for the helper call and
reran the builds. Check that the wide IGMMA is present before
interpreting any register count.

To reproduce the four-byte result use the source versions in this
entry and a fresh Linux container with the checkout mounted read-only
at /repo. Start in /repo/solvers/h100-nvl. The line numbers refer
to this version of the files. Omit the TPOW_SIDE_W2_PACKED substitution
for the original eight-byte result.

```sh
set -e
scratch=$(mktemp -d)
cp *.cu *.h *.cuh "$scratch"
cd "$scratch"
sed -n '1,113p;134,193p' front_trial.cuh > probe.cuh
cat >>probe.cuh <<'END'
__constant__ CUtensorMap tx,tn,tw;
__constant__ const uint32_t* pb;
__constant__ int8_t* po;
}
END
sed -i '1i #include "probe.cuh"' tpow_solver.cu
cat > insert <<'END'
            if constexpr (OnlineChunks==4) {
                if(chunk==chunks-1 && lane==rows-1) {
                    constexpr int period = TEST_PERIOD;
                    if (turn==0 && tid==0) {
                        for(int j=0;j<2;j++)
                        asm volatile("mbarrier.init.shared::cta.b64 [%0],1;"::"r"(base+front_trial::bars+8*j):"memory");
                        asm volatile("fence.proxy.async.shared::cta;":::"memory");
                    }
                    front_trial::join();
                    int st=turn%period;
                    int origin=2048*col+(period==13?160*st:512*(st/3)+192*(st%3)-64*(st%3==2));
                    if(front_trial::width(period,st)==128)
                        front_trial::tile<128>(base,&front_trial::tx,&front_trial::tn,front_trial::pb,origin,front_trial::po);
                    else
                        front_trial::tile<period==13?160:192>(base,&front_trial::tx,&front_trial::tw,front_trial::pb,origin,front_trial::po);
                }
            }
END
sed -i '614r insert' embed_panel_v4.cuh
grep -q 'front_trial::tile' embed_panel_v4.cuh
sed -i 's/^#if TPOW_SIDE_W2_PACKED$/#if 1/' embed_panel_v4.cuh
for i in 13 12; do
echo period=$i
/tools/cuda/bin/nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -I. -I/tools/cutlass-3.9.2/include -I/tools/cutlass-3.9.2/tools/util/include --expt-relaxed-constexpr -Xptxas=-v -DTEST_PERIOD=$i -DTPOW_FRONT_X0_SLOTS=4 -cubin tpow_solver.cu -o trial.cubin >compile.log 2>&1 || { head -28 compile.log; tail -10 compile.log; exit 1; }
grep -A3 "Function properties.*hidden_pipe_front_side" compile.log
grep -E 'ptxas warning|C751[0-9]' compile.log | head -10 || true
/tools/cuda/bin/nvdisasm -c trial.cubin | grep -E 'IGMMA.64x(160|192)x32' > wide.txt
head -2 wide.txt
done
```

Verdict **inconclusive**. Keep the eight-slot default. Both isolated
schedules pass the host and compiler checks but the combined version
fails the spill screen. Test the [mixed tile stores](mixed_trial.md)
first on hardware. A useful future opening experiment would reduce
the live embedding accumulator footprint while preserving whole dots.

# Four-way projection reduction diagnostic, 2026-12-27

Standalone experiment against 56df9a2, outside the worker build.
[Source](../projection_trial.cuh). See [the original budget](front_budget.md)
and [the early-release experiment](projectionplanesresult.md).
The target is less exposed work on the global reduction path. These
measurements only test arithmetic and compiler feasibility.

Each four-by-four cluster uses the worker's PipeRoute44 permutation.
Each row of four blocks shares the eight packed results per thread.
Column c initializes pairs 2c and 2c+1 locally and receives three
contributions to each. The low 32-bit offset of 0x42c000 prevents
carry even after all sixteen contributions. The upper 0x02c000 offset
allows negative partials, which sum modulo 2^32. Compare both words
against independent signed 64-bit sums with the original offsets.

One barrier receives three readiness votes. The other receives
18432 bytes from six remote additions per thread. Both the remote
word and its completion barrier belong to the same other block as
required by the [PTX specification](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-red-async).
Each block votes after seeding and arming, sends after all votes,
then reads after its completion wait. The next vote from a peer
requires that peer to have received this block's preceding data.
The initial and final cluster barriers protect remote lifetimes.

## Verification

Run from solvers/h100-nvl. Host check on macOS arm64 with Clang

    clang++ -O3 -Wall -Wextra -Werror -std=c++17 -x c++ projection_trial.cuh -o /tmp/projection-host
    /tmp/projection-host

The check passed 49152 packed pairs across four synthetic banks,
including both signed extremes. A macOS sanitizer attempt stalled
and was stopped. The sanitizer check passed inside Linux AArch64.

    g++ -O1 -fsanitize=address,undefined -Wall -Wextra -Werror -std=c++17 -x c++ projection_trial.cuh -o /tmp/check && /tmp/check

Offline Linux AArch64 compiler checks in the golang:1.26 image with
the cached toolchains mounted read-only. The older toolkit needed
Bookworm headers to resolve a sinpi/cospi declaration conflict.

    /tools/cuda/bin/nvcc -O3 -arch=sm_90a -std=c++17 --expt-relaxed-constexpr -I/tools/cutlass-3.9.2/include -Xptxas=-v -x cu projection_trial.cuh -o /tmp/c -L/tools/cuda/lib
    dpkg-deb -x /tools/bookworm.deb /tmp/old
    /tools/cuda128/bin/nvcc -Xcompiler -isystem/tmp/old/usr/include/aarch64-linux-gnu -Xcompiler -isystem/tmp/old/usr/include -O3 -arch=sm_90a -std=c++17 --expt-relaxed-constexpr -I/tools/cutlass-3.9.2/include -Xptxas=-v -x cu projection_trial.cuh -o /tmp/c -L/tools/cuda128/lib

Both linked. The folded path used 38 registers on CUDA 13.4.92
and 36 on 12.8.93. Direct used 54 on both. All had zero stack and
spills. For disassembly replace the CUDA 13 link suffix with
`-cubin -o /tmp/c` and run `/tools/cuda/bin/nvdisasm -c /tmp/c`.
Direct emits eight REDG.E.ADD.64. Folded emits two and executes
six REDAS.ADD.64 out of eight static sites. The first implementation
used a cluster barrier per visit. Limiting readiness votes to the
three row peers still emits a predicated MEMBAR.ALL.GPU for release.
The timing impact remains unknown.

## Next hardware check

Build with nvcc -O3 -arch=sm_90a -std=c++17 -x cu projection_trial.cuh
-o /tmp/projection and run /tmp/projection on a Hopper device that
supports 16-block clusters. Run compute-sanitizer with memcheck and
synccheck separately. The executable uses one warmup and eight paired
rounds with alternating order. It checks all 257 visits per launch
and reports CUDA event time. Both paths read synthetic inputs from
global memory, reserve the worker shared allocation and write unique
outputs per visit. The worker would keep inputs in registers and
reuse ring addresses. Do not infer worker performance from this test.
Require an independent live-stage lifetime proof before aliasing the
6144-byte inbox plus two barriers over stage 1. Waiting for votes may
delay the next activation handoff.

Verdict **inconclusive**. No NVIDIA GPU was available. No kernel
execution, hardware conformance, timing, driver telemetry or ranked score.

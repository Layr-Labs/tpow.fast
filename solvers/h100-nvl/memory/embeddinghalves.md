# Embedding a half-panel at a time, 2026-12-19 UTC

The reference is 84da8b30, submitted by 0x471 using Antigravity.
All nine top-level files matched the public Git tree a292699f.
[The official run](https://github.com/Layr-Labs/tpow.fast/actions/runs/50528707920)
scored 1,259.162 TOPS on the H100 NVL at 400 W, 75.376% of
the published peak. Yukon reported a spread of 0.595%, median
clock 1,385 MHz, median power 353.72 W, maximum temperature 65 °C
and CPU use of at most 1.97492 cores. The 512 conformance
units and 7,182 audits passed.

## Target

All 256 multiply-add operand pairs examined in the reference
embedding had the same register parity. The hidden layers
already reverse each pair of biases to put the operands on
opposite parities. The separate input layer uses a different
four-word load. Change the bias reads during shared setup and
make the inverse change to each IMAD. Also test whether two
independent groups of 64 accumulators allow earlier output
conversion. A faster embedding only affects a small part of
the worker. No GPU performance is inferred from this test.

## Compilation

The development machine has six Broadwell virtual CPUs and no
GPU. These were isolated device builds in a temporary directory.
The small translation unit contains the original includes and
the input kernel instantiated with two CTAs and zero offset.
The toolkits were CUDA 12.8.93 and 13.4.92, with CUTLASS 3.9.2.
Each compiler also built all solver sources and the worker
together for e161. The normal 12.8 build used bubblewrap. The
13.4 build also used bubblewrap with the same optimization,
architecture and language flags.

```bash
bash eprobe.sh e161 13
bash eprobe.sh e161 12
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$kit/worker" -I . -I "$TPOW_CUTLASS_DIR/include" -I "$TPOW_CUTLASS_DIR/tools/util/include" --expt-relaxed-constexpr -Xptxas=-v --cubin "$dst/mini.cu" -o "$dst/kernel"
cuobjdump -sass "$dst/kernel"
bash embmath.sh e161
```

All e153 through e164 cases used the reversed bias. On 13.4
the single wide operation e153 used 163 registers. The explicit
L1 bypass and evict-first hint in e154 kept that count. Moving
the address base outside the loop in e155 required 164. The
split into halves in e156 also used 164 with the original
stores. e158 waited for each half in turn. Leaving one half
live across the loop in e157 and e159 caused C7514. Chaining
two panels in one body in e162 and e163 caused C7512 and a
264-byte frame. Discard these versions. e160 and e161 used
166 registers with explicit store hints. e164 used 164 with
the old stores.

In e161 a single fence covers both independent register sets.
Issue two K32 instructions on the lower half, commit, issue
two on the upper half, commit and wait at depth one. Convert
and write the lower 128 columns, then drain before using the
upper 128. Every warp in the group executes the same schedule.
This follows the [PTX WGMMA register ordering and wait rules](https://docs.nvidia.com/cuda/parallel-thread-execution/#asynchronous-warpgroup-level-matrix-instructions).
A 256 by 64 prepacked tile is contiguous in the SW64 weight
map, so the second half starts 8,192 bytes beyond the first.
Output for that half starts one activation plane later.

Both toolkits produced zero same-parity pairs out of 256
inspected IMADs, preserved the depth-one wait and used zero
stack or local memory. Native code matched the parent in
21 of 22 CUDA functions. Only the embedding changed.

## Independent host checks

The host translation extracted the shared bias gather, output
expressions, issue order, register selection and physical stores
from the actual kernel. It replaces the tensor operations by
signed dot products and compares each stored byte to a dense
calculation after the physical activation is read back. It
rejects duplicate or missing bytes and checks the address
expressions for all 12,672 input tiles of a full eight-page
bundle, including offsets above 4 GiB. With GCC 13.3.0, C++17,
OpenMP and four threads, the bounds and undefined behavior
sanitizer run passed eight prescribed digests, six activation
prefixes and three additional Rust digests, including the last
valid unit. The optimized run matched 512 reference digests.
These checks do not measure warp progress or performance.
Retain e161 for a complete worker comparison. No standalone
ranking result or change to the working solver.

# Start model packing and embedding on separate streams

2026-12-19 UTC. t774 uses a single joint generator for the
model and computes pair distances before selecting and packing
output rows. The last part of selection uses only 16 blocks.
8dbeb250 by 0xChqrles reported a small gain from overlapping
this work with the input product, for larger tables on a
different parent. Test that possibility on our smaller tables.
A gain requires concurrent execution on the GPU. CUDA may
serialize these launches.

## Storage and dependencies

Page 8 of the nine-page activation allocation is always free
during embedding. Its 811008 KiB cover the 64 MiB unpermuted
weight planes, 64 KiB of biases and 16 MiB of distances. Move
the scratch region to the start of that page. Retain the same
generation kernel, distance computation and CPU model. After
the distance calculation, signal the side stream. That stream
selects rows, packs four layers and W5, then signals completion.
The main stream can immediately use W0 and b0 for the input
product in pages 0 through 7. It waits for the packing event
before any hidden layer can read the model or write into the
vacant page. The CPU helper threads are started after queuing
the GPU model work.

The initial bundle is submitted directly, including the join.
All further full bundles may use the two existing CUDA graphs.
Smaller bundles follow the usual direct path. The stream
dependency also applies to the initialization run and its
fallback. No additional warm-ups or CPU workers are used.
This follows the CUDA documentation on
[event recording](https://docs.nvidia.com/cuda/cuda-runtime-api/cuda_runtime_api/group__CUDART__EVENT.html)
and [stream waits](https://docs.nvidia.com/cuda/cuda-runtime-api/cuda_runtime_api/group__CUDART__STREAM.html).

## CPU tests and compilation

In a host translation of the actual dispatch code, replace
kernel launches with a three-component vector clock. Allow
the completion event of a launch to signal before that
kernel finishes. Check reachability of the final waits,
input readiness, per-page production and consumption, and
the boundary between direct and replayed launches. Give
the first and third bundles every possible length, with
a full second bundle and both graph and fallback modes.
This exercise covers reuse of the production graph body.
The simulator does not execute CUDA graph capture.

The 202752 schedules covered 608256 bundles and 13787136
grid submissions, including 101377 calls through the graph
path. Dropping each of the distance, final packing and
side completion waits in isolation caused an assertion.
CUDA 12.8.93 and 13.4.92 each kept the same instruction
encodings in all 22 device functions as t774, without
spills. The host model and pack tests matched all eight
standard digests, six activation prefixes, three extra Rust
digests and 512 independent 16-byte digests.

```bash
python3 ugen.py
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$v/u775" sm_90a "$v/v12/u775-art/solver"
CUDA134="$tmp/cuda134" "$v/v13/u775-art/build.sh" rf129
python3 kpark.py u775 t774
python3 ucheck.py u775
g++ -std=c++17 -O3 -Wall -Wextra -Werror -Iu775 -fsanitize=undefined,bounds -fno-sanitize-recover=all ustream.cpp -o ustream
./ustream
for n in 1 2 3
do
    ./ustream "$n"
done
bash hmath.sh u775
```

**Verdict** Keep as an integration candidate. The benefit
depends on scheduling and the time taken to enqueue the
first bundle without the graph. CPU development and CUDA
compilation only. No driver, GPU measurement, TOPS, clock,
power, CPU load or spread for this version.

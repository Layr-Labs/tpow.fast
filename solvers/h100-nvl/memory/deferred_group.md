# One format check per four deferred units

2026-12-25 · H100 NVL · TPoW-v1

The goal is to reduce the work of preparing a deferred digest while
the next bundle is starting. This changes only the paired reader in
`solvers/h100-nvl/tpow_solver.cu` and its experiment notes. The GPU
throughput effect is unknown.

## Provenance

This builds directly on Meganpark980320's Yukon submission
`70399f7d-5ecd-4bdb-ab2a-498b88aed04b` at commit
`4a5508a911b6bcd55ed9afd01183c13df9c81c8a`. It retains the inherited
packed head ring, deferred scheduling and lane mapping. The change is
to select the representation once before loading the four units and to
move the bias reads to the raw path. This applies the idea of
retaining uniform branches from [Moll and Hack, PLDI 2018](https://compilers.cs.uni-saarland.de/papers/moll_parlin_pldi18.pdf).
The original per-unit branches already agree across lanes. The extra fact
here is agreement across **four consecutive units**.

## Why the outputs should agree

The front-side kernel only consumes a previous full bundle. Phase p of
run r starts at 32r + 4p. The packed prefix ends at zero or a multiple
of 48 units. A group starting on a multiple of four cannot straddle that
boundary. The candidate keeps the same four ordered load addresses and
shared destinations. It reads biases and requantizes only in the raw case.
The ring address helper, barrier, digest function and unit numbers stay
unchanged. This argument depends on the four-unit phase and aligned
prefix. Recheck both if the layout changes.

## Checks and limits

On Apple Silicon using Colima Linux arm64, CUDA 13.4.92, CUTLASS 3.9.2,
GCC 14.2 and the sm_90a target, both device-only builds succeeded.
The branch is enabled for the default CUDA 13 configuration.
The host enumeration covered 494,208 units exactly once per configuration
and all 128 lane addresses. With 308 packets, 119,796 of 123,552 phases
used packed data (96.96%). This fraction applies to deferred bundles only.

| hidden_pipe_front_side | Base | Candidate |
|---|---:|---:|
| Packed path instruction slots, including branches | 68 | 43 |
| Bias load instructions on that path | 4 | 0 |
| Registers per thread | 168 | 168 |
| Stack frame / spill loads / spill stores in bytes | 0 / 0 / 0 | 0 / 0 / 0 |
| Barriers reported by ptxas | 9 | 9 |

Count the packed path from immediately after the previous-input branch
through the fourth shared store, following taken branches. For these
builds, nvdisasm offsets in hexadecimal, half-open ranges, 16 bytes per slot:

- Base: 8da0..9ea0 excluding 8e70..9130, 91f0..94b0, 9570..9830,
  98f0..9bb0, 9c70..9ce0, 9d00..9d70, 9d90..9e00 and 9e20..9e90.
- Candidate: 8da0..8e50 and 9b70..9d70.

The counts describe generated instructions. GPU cycles were not measured. The baseline loads can
hit cache. Other concurrently running work may determine completion time.
The raw path can also change timing. The Linux arm64 worker linked, using
the non-x86 CPU fallback. There was no GPU, conformance run, power
measurement or TOPS measurement. Compare full ordered digests including
deferred bundles and fallback, then interleave repeated 400 W H100 NVL
runs with the control before claiming a speedup.

The compiler results above were reproduced after simplifying the original
prototype to share the four-unit check across layouts. The new code retains
the conditional zero stores on the raw path. With JIT zeroing disabled,
packed_head_units always returns zero. All 93,848 disassembled instruction
lines outside the front-side section matched the control after normalizing
local label numbers and anonymous namespace IDs.

The benchmark host test passed all eight v1 vectors, including 2^32+5 and
2^40. It exercises the device header on CPU, not this kernel. A separate
temporary C++ check extracted the reduction body up to its barrier and
substituted ordinary memory accesses for PTX. With 1,536 units, 33 strip
counts, both page parities and 128 words per unit it matched the per-unit
reference for 12,976,128 words per configuration. The four simulated
(front home, UA ring, JIT zero) cases were (1,1,1), (0,1,1), (0,0,1) and
(1,1,0). This checks selection, addressing and packing, not GPU ordering.

## Reproduction

From the benchmark root run the known-answer test. The Python 3 check
below enumerates the full default bundle.

```sh
TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json
```

On macOS, `TPOW_OFFLINE_SETUP=1 yukon setup --track h100-nvl` stopped
at the bubblewrap check and `yukon run --track h100-nvl` could not find
a native nvcc. The device builds used a separate Linux container on
the same Mac. No local NVIDIA GPU was available.

Use 4a5508a for the control. For each version, in the solver directory
with CUDA on PATH, set WORKER and CUTLASS to absolute paths to the worker
directory and pinned CUTLASS tree. Use distinct OUT names. The final
command checks linking in the local Linux arm64 container with the CUDA
redistributable under /tools/cuda. Ranked builds use tools/build-solver.sh.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I"$WORKER" -I. -I"$CUTLASS/include" --expt-relaxed-constexpr -Xptxas=-v -cubin tpow_solver.cu -o "$OUT.cubin"
nvdisasm -c "$OUT.cubin" > "$OUT.dis"
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I"$WORKER" -I. -I"$CUTLASS/include" --expt-relaxed-constexpr -Xptxas=-v -L/tools/cuda/lib "$WORKER/main.cpp" amx.cpp tpow_solver.cu -o "$OUT.worker"
```

```python
# Exhaustively enumerate deferred front-side calls for default K and both packet counts.
# No device code is executed.
visits = 39 * 264
batch = visits * 48
lanes = [(i & 7) | ((i & 24) << 2) | ((i & 96) >> 2) for i in range(128)]
words = [((f >> 1) & 15)*8 + (f >> 5)*2 + (f & 1) for f in lanes]
assert sorted(lanes) == sorted(words) == list(range(128))
for packets in (308, 309):
    packed = (visits - packets - 5) * 48
    seen = bytearray(batch)
    count = 0
    for first in range(2):
        for col in range(2):
            for step in range((visits*6 - first + 1)//2):
                run = (step // 8)*4 + first*2 + col
                start = run*32 + 4*(step % 8)
                count += start < packed
                for u in range(start, start+4):
                    assert (u < packed) == (start < packed)
                    assert not seen[u]
                    seen[u] = 1
    assert all(seen) and count*4 == packed
    print(packets, count, batch//4, count*400/batch)
```

## Independent bias tests on the grouped build

The regular L3 4x2 cluster uses the same column on every visit. Increasing
TPOW_KEEP_L3MID moves 64-bit shared bias loads to the first visit. It may
also raise register pressure. Repeat the device build above with just one
extra -D flag per row. The table gives ptxas results for the affected
hidden_pipe_l34 specialization, with spill stores and loads in bytes.
The last column counts LDS.64 instructions for bias pairs after the first
visit in the 4x2 specialization, from nvdisasm.

| Extra flag | Kernel | Registers | Stack bytes | Spill stores / loads | Repeated loads |
|---|---|---:|---:|---:|---:|
| Default (6 pairs) | 4x2 | 155 | 0 | 0 / 0 | 26 |
| -DTPOW_KEEP_L3MID=12 | 4x2 | 166 | 0 | 0 / 0 | 20 |
| -DTPOW_KEEP_L3MID=13 | 4x2 | 167 | 0 | 0 / 0 | 19 |
| -DTPOW_KEEP_L3MID=14 | 4x2 | 168 | 0 | 0 / 0 | 18 |
| -DTPOW_KEEP_L3MID=15 | 4x2 | 168 | 0 | 0 / 0 | 17 |
| -DTPOW_KEEP_L3MID=16 | 4x2 | 168 | 8 | 8 / 8 | — |
| -DTPOW_L3_SPARE_REGS=1 | 1x2 | 168 | 64 | 96 / 120 | — |
| -DTPOW_KEEP_L4=6 | 4x4 | 168 | 8 | 4 / 4 | — |

Reject the three spilling builds. The combined spare-register option also
changes the side kernel, so it cannot isolate the 4x2 change. Test 13
pairs separately on hardware first. It removes seven repeated loads while
keeping the 4x2 section at 2,224 instruction slots and using one register
below the 168 limit. The 15-pair build grew to 2,240 slots. The 4x2 cluster
may already have slack. Leave the default at six for a clean first test of
the deferred reader. No bias variant was timed or enabled.

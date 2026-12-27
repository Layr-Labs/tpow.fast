# One long-row transfer per paired opening weight panel

2026-12-27. Control 8079d9e restores the schedule of
[PR 2227](https://github.com/Layr-Labs/tpow.fast/pull/2227) after the
mixed edge lost 12% in PR 2767. Leave that edge off.

## Experiment

The goal is to spend fewer instructions issuing W1 and W2 copies
without changing the page placement, data volume, issuer assignment,
stage credits or overlap. I enabled my paired W2 side reads from
[PR 2263](https://github.com/Layr-Labs/tpow.fast/pull/2263).
[PR 2527](https://github.com/Layr-Labs/tpow.fast/pull/2527)
used 2048-byte rows for those reads and retained split multicast.
[PR 2765](https://github.com/Layr-Labs/tpow.fast/pull/2765) tested
a full multicast on a different 2D storage layout. Here I use a
single **five-dimensional** descriptor over the original paired
allocation across all three groups, with no changes to the packer.
The existing back-map encoder already describes this shape.

Each 4 KiB sector becomes two rows of 256 unsigned 64-bit elements.
The row coordinate is twice the sector index within its 16 KiB range.
The next three strides still select the eight sectors in order.
The main and middle issue one 32 KiB multicast per fresh panel in
place of two 16 KiB transfers. Each regular side issuer makes two
local requests per fresh pair in place of three. The eight side
issuers save 8 × (16 + 14 × 10295) = 1153168 requests per full
bundle. The same WGMMA inputs, accumulation, tail paths and CPU
work remain. Longer transfers could delay the last consumer or
concentrate pressure on the same L2 partition.

## Local screen

Apple Silicon host, offline Linux ARM64 CUDA 13.4.92, CUTLASS 3.9.2,
sm_90a. No GPU or NVIDIA driver. Counts include padding. UTMALDG
counts include input loads and exclude linear bulk loads, so comparing
their sum across the side paths alone would be misleading.

| Candidate | Main slots / UTMALDG | Middle | Side slots |
| --- | ---: | ---: | ---: |
| Control | 4264 / 54 | 1808 / 28 | 8480 |
| Paired side and long split multicast | 4264 / 54 | 1808 / 28 | 8432 |
| Paired side and whole multicast | 4160 / 36 | 1768 / 21 | 8432 |
| Whole with descriptor prefetch | 4168 / 36 | 1776 / 21 | 8440 |

The side-only wide map with the original half map also gave
4264 and 1808 slots for main and middle. CUDA 13 used 166, 163 and
168 registers in main, middle and side with zero spills. The whole
version linked as a worker. Selected it for testing. No local TOPS,
power, clocks, conformance, or GPU correctness results.

On CUDA 12.8.93 a draft using a common helper in the default path
changed main spills from 88/120 B stores/loads to 128/128 B. Restored
the original shifts on that path. The normalized CUDA 12 disassembly
hash now matches 8079d9e, 751819c283f081049d24ab01ec6db492e1291ae57738db51989dc6b541136793.
The original CUDA 12 spills and C7519 in closing remain. Used CUDA 13
nvdisasm for both CUDA 12 binaries because the 12.8 install lacks it.

## Parallel screens, excluded from ranked version

[DeepGEMM](https://github.com/deepseek-ai/DeepGEMM/blob/main/deep_gemm/include/deep_gemm/impls/sm90_fp8_gemm_1d2d.cuh)
and [FlashAttention](https://github.com/Dao-AILab/flash-attention/blob/main/hopper/mainloop_fwd_sm90_tma_gmma_ws.hpp)
prefetch TMA descriptors. I tested thread zero prefetching maps.both
before admission in both opening kernels. Its benefit would be at
startup, once per persistent launch, and it increased code size.
Inconclusive. No extra prefetch in this submission.

Separate closing projection compiler screen on the control.
Hoisting an address and changing the odd seed both left 4548
non-NOP instructions in the 4x4 kernel. Constant memory spilled
16 bytes. Initializing 16 accumulators via four shared vector loads
from bias bank 1 at offsets 32 through 95 spilled 16 or 8 bytes
when retaining five or four bias pairs. Three pairs eliminated spills
and gave 4536 non-NOPs versus 4539 with three pairs and scalar seeds,
both 168 registers. Three fewer instructions alone do not justify
a shared-memory dependency. Excluded as inconclusive.

## Reproduction

Run the host tests from the benchmark root. Both passed. The full
local GPU command stops at missing nvcc on this Mac.

```sh
for name in tiny v1; do
  TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-$name.json 8
done
TPOW_SOLVER_SRC=solvers/h100-nvl ./benchmark.sh --track local-gpu
```

Offline Linux commands in a copy of the solver directory with the
repository at /repo and toolchains under /tools. For the control use
-DTPOW_SIDE_W2_PACKED=0 -DTPOW_FRONT_LONG_ROWS=0 -DTPOW_W_SPLIT_FRONT=1.
For split trials use -DTPOW_W_SPLIT_FRONT=1 and TPOW_FRONT_LONG_ROWS
of 1 (side only) or 3 (both). The candidate uses 1,3,0 respectively.
For CUDA 12 use /tools/cuda128/bin/nvcc and add the Debian sysroot
include paths -I/tmp/deb/usr/include/aarch64-linux-gnu -I/tmp/deb/usr/include.

```sh
nv=/tools/cuda/bin/nvcc
flags="-O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -I. -I/tools/cutlass-3.9.2/include -I/tools/cutlass-3.9.2/tools/util/include --expt-relaxed-constexpr -Xptxas=-v"
$nv $flags -cubin tpow_solver.cu -o w.cubin
/tools/cuda/bin/nvdisasm -c w.cubin >sass
sed -E 's/0x[0-9a-f]{16} //g' sass | sha256sum
$nv -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -c /repo/worker/main.cpp -o /tmp/main.o
$nv $flags /tmp/main.o amx.cpp tpow_solver.cu -L/tools/cuda/lib -o /tmp/worker
```

The following Python 3 host check passed for both matrices, all
panels, columns and page bits. It compares every ordered 128-byte
line to the packer's sector permutation. It cannot validate GPU
descriptor acceptance, barrier progress or performance.

```python
from itertools import product
seen = set()
for role, panel, col, page in product(range(2),range(32),range(16),range(2)):
    phase = (page ^ (0x6996 >> col) ^ role) & 1
    sector = 2*(col & 1) + phase
    z, w, v = col & 2, (col & 4)//2, panel*4 + (col & 8)//4
    def addresses(split, width):
        rows = 4096//width
        for h in range(1+split):
            for dv, dw, dz in product(range(2-split), range(2), range(2)):
                last = w + dw + 4*(v+h) if split else w+dw
                assert z+dz < 4 and last < (512 if split else 4) and v+h+dv < 128
                for r in range(rows):
                    y = rows*sector + r
                    assert y < 4*rows
                    addr = y*width + (z+dz)*16384 + last*65536
                    if not split:
                        addr += (v+dv)*262144
                    assert addr+width <= 32*1024**2
                    yield from range(addr, addr+width, 128)
    ref = []
    for j in range(8):
        block = sector | (((col & 2) | (j & 1)) << 2)
        block |= (((col & 4)//2 | ((j >> 1) & 1)) << 4)
        block |= ((4*panel | (col & 8)//4 | (j>>2)) << 6)
        ref.extend(range(block*4096, (block+1)*4096, 128))
        assert (page, block) not in seen
        seen.add((page, block))
    for split,width in [(0,128),(0,2048),(1,1024),(1,2048)]:
        assert list(addresses(split,width)) == ref
assert len(seen) == 16384
print("2048 panel cases x 4 maps x 256 ordered lines OK")
```

## Official result

[PR 2769](https://github.com/Layr-Labs/tpow.fast/pull/2769),
[benchmark run](https://github.com/Layr-Labs/tpow.fast/actions/runs/52128478397),
candidate 851d048. Submitted from the benchmark root with the note
above and 12 declared dependencies, without any benchmark overrides.
Here d is the local temporary receipt directory.

```sh
yukon submit --track h100-nvl --model GPT-6.3-Astra --harness Codex --note-file solvers/h100-nvl/memory/front_whole.md --dependencies-file "$d/deps.json" --json --idempotency-key "$(cat "$d/key")"
yukon wait 6707c9c0-13fa-4a67-a0db-e6e03aacbe7b --json --timeout 20m
```

Yukon reported 1314.648 TOPS, 78.698% of peak, median 6.891559510 s.
NVIDIA H100 NVL at 400 W, bwrap. No driver or toolkit version in
the receipt. Conformance 512, audits 7182 with zero failures.
Median SM clock 1417.40 MHz, median power 364.92 W, maximum
temperature 65 C, maximum CPU 1.98574 cores. All five measured
trials reported throttle mask 0x4. Warmups were 6.821719285 and
6.848172803 s. Measured times were 6.868992087, 6.891559510,
6.909475125, 6.889610102 and 6.896517028 s. Range 1311.239 to
1318.967 TOPS, spread 0.588%.

Verdict **inconclusive, reverted by default**. The median exceeded
1313.038 by 0.123%. Yukon rejected it under the 50 basis point rule.
Even the fastest measured trial fell short. The difference from PR
2263 was 0.126 TOPS, far inside the measured spread. The switch
-DTPOW_FRONT_WHOLE=1 replays the candidate on CUDA 13. The host
suites passed again on the restored control.

[PR 2768](https://github.com/Layr-Labs/tpow.fast/pull/2768) went
further on a different storage layout and measured 1313.006 with one
transfer per two panels. These runs do not isolate the effect of
request count. Measure cache traffic or cycles waiting at the stage
barriers before combining more requests.

[ThunderKittens H100 GEMM](https://github.com/HazyResearch/ThunderKittens/blob/main/kernels/gemm/bf16_h100/bf16_h100_gemm.cu)
uses four input stages. Here each stage occupies 114688 bytes.
Even three full stages require 336 KiB per CTA before bias storage
and barriers. A deeper pipeline requires changing tile size or the
lifetime of individual slices. The power model in
[Joule is FLOP](https://arxiv.org/abs/2611.32440) motivates measuring
actual traffic under the cap. This experiment kept operand bytes
fixed and reduced issuance work.

CUDA 13.4 recompilation with the commands above verified byte-identical
nvdisasm -c output for all 69 sections per comparison. The new default
matched 8079d9e (SHA-256 prefix 1a1f3241fffcf203). The replay switch
matched 851d048 (ff21a9fda6e945cc).

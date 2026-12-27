# Fold paired W3 and W4 into a single origin per transfer

2026-12-27, H100 NVL. The control at 0416381 has the CUDA 13
device code of my PR 2227. Use my [PR 2769](https://github.com/Layr-Labs/tpow.fast/pull/2769)
as the more relevant comparison at 1314.648 TOPS. Keep its full
opening panels and paired W2 side reads. The equal X1 transfers and
four-page Y2 groups from PR 2770 remain disabled after 1314.495 TOPS.

## Objective and evidence

My [PR 2232](https://github.com/Layr-Labs/tpow.fast/pull/2232)
selected W3 and W4 sectors by the inferred home of the consuming
cluster. That scored only 1309.429 TOPS at 1405.74 MHz. Compared
with linear weights, the main closing kernel grew from 4592 to
4792 slots and only three L4 bias pairs could stay live. This run
asks whether the same placement can work with less address arithmetic
and more register reuse. [PR 2764](https://github.com/Layr-Labs/tpow.fast/pull/2764)
also tried one row coordinate with a different physical layout spread
across sixteen pages. I use the original sector packer within each
2 MiB page for all closing readers, including the side and supplemental
pairs. This avoids separate remapping or a second copy for those readers.
The linear images still exist for the other execution paths.

In a full CUDA 13 bundle there are 10296 visits and 307 packets,
hence 9989 regular visits and 9824 supplemental steps. Per regular
K step the L3 main clusters request 12 pairs of weight panels,
the middle requests two, and the four side pairs request eight.
L4 main requests 16. Every pair is 64 KiB. On every regular visit
after the first, two of sixteen steps reuse both panels. Each
supplemental layer has two readers, skipping two weight steps at
the noninitial multiples of eight. Including both layers, the
requested W3/W4 payload in KiB is

    38 * 64 * (14 * 9989 + 2) + 2 * 128 * (16 * 9824 - 2 * (9824/8 - 1))
    = 379721216 KiB per full bundle.

This counts source requests before hardware caching and multicast.
The payload is unchanged. The hoped-for gain comes from fewer
requests crossing the partition boundary, which needs device evidence.
The extra 32 MiB pack is timed. Descriptor processing, lookup latency
or inaccurate locality probes may negate the gain. A faster median
would not isolate which of the two closing changes mattered.

## Implementation

In tpow_solver.cu keep pair_nvl_weights and the phase probe from
PR 2232. For panel p, column c and role bit r, b is the XOR of the
page phase, column parity and r. In units of 2048 bytes the start is

    512*p + 32*(c&8) + 16*(c&4) + 8*(c&2) + 4*(c&1) + 2*b

The packer's eight 4096-byte sectors correspond to all combinations
of three offsets of 16384, 65536 and 262144 bytes. Their order is
unchanged. The 5D descriptor uses a variable second coordinate and
zero origin on all other axes. Its 256 by 2 by 2 by 2 by 2 UINT64
box delivers 32768 bytes. The 4D half-panel transfer at the L4 turn
adds 128 rows for the upper half and omits the last axis. The row
coordinate includes the complete origin, so the outer strides
overlap the nominal row extent, as in the existing Y1 gathering
scheme. Only the visited coordinates are used. This needs H100
validation of the descriptor encoding as well as the data.

The main and middle paths select from a 2048-byte constant table
built during initialization after measuring the same allocation used
by the packer. Both roles and all panels and columns are populated.
Side paths calculate the identical expression directly. Preserve
the role swap, K reversal, issuer masks, byte credits and return
protocol. Use the uniform L4 broadcast from my PR 2255 with eleven
retained bias pairs. Its side bias and changed first commit are off.
No changes to dot products, quantization, CPU work, tails or output.

## Parallel compiler screens

Offline Linux ARM64, CUTLASS 3.9.2, CUDA 13.4.92 sm_90a. Slot counts
include padding. F denotes the five-dimensional half panel and H the
four-dimensional half. These are compiler results with no local GPU.

| Address path and L4 bias pairs | Main slots | Side spill store/load bytes |
| --- | ---: | ---: |
| Full lookup, F3 | 4704 | 72/72 |
| Full lookup, F5 | 4712 | 72/72 |
| Direct arithmetic, F3 | 4832 | 0/0 |
| Opaque panel input in all lookups, F5 | 4728 | 56/64 |
| Opaque panel input on side only, F5 | 4712 | 56/64 |
| Select even panel then add low panel bit, F5 | 4752 | 88/88 |
| Main and middle lookup, side arithmetic, F5 | 4712 | 0/0 |
| Mixed, broadcast F7 | 4640 | 0/0 |
| Mixed, PR 2255 F11 including 13 side pairs | 4640 | 4/4 |
| Mixed, PR 2255 F10 with 12 side pairs | 4648 | 0/0 |
| Mixed, PR 2255 H8 with 12 side pairs | 4640 | 0/0 |
| Selected mixed, broadcast H11 | 4640 | 0/0 |

The selected closing main, middle and side used 168, 155 and 164
registers with 4640, 2296 and 5648 slots. CUDA 13 linked the full
worker without spills. CUDA 12.8.93 retained the control disassembly
hash prefix 751819c283f08104 including the existing 80-byte frame,
88/120 spill bytes and closing C7519 diagnostic.

## Reproduction

From the repository root both host suites passed eight units each.
The native macOS local GPU benchmark stops at missing nvcc. The Mac
has no NVIDIA device or driver. The only device trial is through Yukon.

```sh
for name in tiny v1; do
  TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-$name.json 8
done
TPOW_SOLVER_SRC=solvers/h100-nvl ./benchmark.sh --track local-gpu
```

Offline commands in a scratch copy of the source directory with the
repository mounted at /repo and toolchains at /tools. CUDA 12.8 uses
/tools/cuda128/bin/nvcc with -I/tmp/deb/usr/include/aarch64-linux-gnu
-I/tmp/deb/usr/include and CUDA 13 nvdisasm. The original 5D closing
path is available with -DTPOW_PAIRED_ROWS=0 -DTPOW_BACK_NVL5D=1.

```sh
nv=/tools/cuda/bin/nvcc
flags="-O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -I. -I/tools/cutlass-3.9.2/include -I/tools/cutlass-3.9.2/tools/util/include --expt-relaxed-constexpr -Xptxas=-v"
$nv $flags -cubin tpow_solver.cu -o w.cubin
/tools/cuda/bin/nvdisasm -c w.cubin >sass
$nv -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -c /repo/worker/main.cpp -o /tmp/main.o
$nv $flags /tmp/main.o amx.cpp tpow_solver.cu -L/tools/cuda/lib -o /tmp/worker
```

This host test extracted the actual table builder, origin and packer
expressions. It checked the ordered 16-byte vectors of both full and
half reads, uniqueness, partition parity and bounds for six phase
patterns. 12582912 vectors passed in the native non-sanitized test
and under Linux ASan and UBSan. The macOS sanitizer process was
stopped after it stalled. It is excluded from the results.

```sh
python3 - <<'PY' | docker run -i --rm --network none golang:1.26 sh -c 'g++ -x c++ -O2 -std=c++17 -fsanitize=address,undefined - -o /tmp/check && /tmp/check'
from pathlib import Path
import tempfile,subprocess
src=Path('solvers/h100-nvl/tpow_solver.cu').read_text()
def part(a,b):
    start=src.index(a)
    return src[start:src.index(b,start)]
test="""#include <cstdint>
#include <cassert>
#include <cstdio>
#include <vector>
"""+part('constexpr unsigned back_row_origin','\n#if TPOW_BACK_ROW == 1')+"""
int main(){
  unsigned long long checked=0;
  for(unsigned back_order : {0u,65535u,0x5555u,0xaaaau,0x913au,0x00ffu}){
"""+part('uint16_t origins[2][32][16];','if (cudaMemcpyToSymbol(c_back_row')+"""
    std::vector<bool> seen(1u<<21);
    const unsigned phase=back_order;
    for(unsigned i=0; i<(1u<<21); ++i){
"""+part('const unsigned role = i >> 20, panel = (i >> 15)','\n#if TPOW_MIXED_EDGE')+part('const unsigned dz = (i >> 8)','\n#if TPOW_BACK_NVL5D')+part('const unsigned pbit = ((phase >> (panel >> 1u))','\n    paired[(blk4k')+"""
      unsigned dst=(blk4k<<8)|(i&255u);
      unsigned y=origins[role][panel][col];
      unsigned a=y*2048u + dz*16384u+dw*65536u+dv*262144u+(i&255u)*16u;
      unsigned b=(y+dv*128u)*2048u+dz*16384u+dw*65536u+(i&255u)*16u;
      assert(a==dst*16u && a==b && y+dv*128u+1u<16384u);
      assert(a < (32u<<20) && !seen[dst]); seen[dst]=true;
      assert((a>>21)==panel/2);
      assert(((__builtin_popcount(a&0xab000u)^(phase>>(panel/2)))&1u)==role);
      ++checked;
    }
  }
  printf("%llu aligned vectors match full and split maps\\n",checked);
}
"""

print(test)
PY
```

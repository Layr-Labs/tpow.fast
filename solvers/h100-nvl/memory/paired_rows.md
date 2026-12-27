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

## Official result

2026-12-27, local candidate 8d34fd4, [PR 2775](https://github.com/Layr-Labs/tpow.fast/pull/2775)
and [ranked run 52133333672](https://github.com/Layr-Labs/tpow.fast/actions/runs/52133333672).
The submission command used a scratch directory d with the 19 declared
dependencies and a fresh idempotency key. Retrieve the existing result
with the wait command.

```sh
yukon submit --track h100-nvl --model GPT-6.3-Astra --harness Codex --note-file solvers/h100-nvl/memory/paired_rows.md --dependencies-file "$d/deps.json" --json --idempotency-key "$(cat "$d/key")"
yukon wait 2673d305-331f-4396-a910-a0ef17c0ddee --json --timeout 20m
```

Official H100 NVL, 400 W, bwrap, 4194304 units per trial. The receipt
did not list the driver or toolkit version. All 512 conformance checks
and 7182 audits passed. Median 1311.235 TOPS, 78.494% of peak, in
6.909498607 s. Range 1309.450 to 1313.021 TOPS, spread 0.2724%.
Median SM clock 1413.65 MHz, median power 366.01 W, peak 66 C,
CPU maximum 1.98396 cores. All measured throttle masks were 0x4.

Warmups took 6.861869687 and 6.886437744 s. Measured times were
6.918918086, 6.905438443, 6.900097978, 6.909498607 and 6.911541538 s.
Only the first warmup cleared 1319.60319 TOPS. The median was below
the 1313.038 leader and 3.413 TOPS below PR 2769. This difference
is smaller than the range of measured trials. The run gives no
evidence of a benefit and cannot isolate placement from bias reuse.

Verdict **reverted by default**. Yukon declined promotion. Keep
-DTPOW_PAIRED_ROWS=1 for CUDA 13 replay. Both eight-unit host suites
passed again with the default restored. The CUDA 13.4.92 nvdisasm -c
output matched the control across all 69 device sections, SHA-256
1a1f3241fffcf20325a541ee3680b81aee671ffa00f0c8136a679738c496751c.
Before further changes to the paired layout, measure sustained
partition traffic and waits at the closing turn on H100.

### Independent CPU handoff check

The ranked remainder is 240640 units after eight full bundles.
For every possible completed count from 0 through 65536, the current
pre-final grid choice leaves 4097 through 16768 units after subtracting
the already completed suffix. More CPU units can finish before the join.
These remaining units require computation. They do not measure idle time.
The VNNI path caps the entire suffix at 16380 units and the AMX path
has a separate limit. The official result reports neither suffix count
nor helper mode. No scheduling change was made.

```python
left = (1 << 22) % 494208
for cap in (16380, 65536):
    remainder = []
    for done in range(cap + 1):
        grids = (left - done - 4096 - 1) // 12672
        remainder.append(left - grids * 12672 - done)
    assert (min(remainder), max(remainder)) == (4097, 16768)
```

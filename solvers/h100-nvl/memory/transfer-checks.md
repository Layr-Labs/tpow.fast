# Verify shared-memory destinations and multicast masks on a CPU

Use this after the [schedule check](band-checks.md) when changing a
sender, a cluster shape or a shared-memory layout. It takes the producer
from `tpow_solver.cu` and substitutes host callbacks for PTX sends, barrier
credits and waits. The callbacks attach source addresses to the individual
pieces of each shared slot. A second pass checks the addresses that each
consumer requires, including any pieces retained from an earlier tile.

The input arrays reserve virtual address space. The checker reads only
the bias array. It requires a 64-bit host, Bash, Python 3 and a C++17
compiler with bounds and undefined-behavior sanitizers. Run from the
benchmark root. This checks addressing and barrier accounting. Device
ordering and inter-warp races still need testing on hardware.

```bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -f "$tmp/check" "$tmp/check.cpp" && rmdir "$tmp"' EXIT
python3 - >"$tmp/check.cpp" <<'PY'
from pathlib import Path
import re

s = Path("solvers/h100-nvl/tpow_solver.cu").read_text()

def section(start, end):
    i = s.index(start)
    return s[i:s.index(end, i + 1)]

def callback(match):
    ptx = match.group(1)
    args = re.findall(r'"[rnlh]"\((.*?)\)\s*(?=,\s*"[rnlh]"|$)', ptx, re.S)
    if ptx.startswith('"mbarrier.arrive.expect_tx.'):
        assert len(args) == 2
        return f'expect({args[0]}, {args[1]});'
    assert ptx.startswith('"cp.async.bulk.')
    n = re.search(r'\[%1\], (\d+|%3), \[%2\]', ptx)[1]
    count = args[3] if n == '%3' else n
    mask = args[3] if 'multicast::cluster' in ptx else '(1u << rank)'
    return f'send({args[0]}, {args[1]}, {args[2]}, {count}, {mask});'

body = section("    auto issue =", "    issue(0u, 0u);")
body = body.replace("#pragma unroll", "")
body = re.sub(r'asm volatile\("createpolicy[^;]*;[^;]*;', '', body)
body = re.sub(r'uint64_t (activation|policy);', '', body)
body, n = re.subn(r'asm volatile\((.*?) : "memory"\);', callback, body, flags=re.S)
assert n == 7 and "asm volatile" not in body
mapping = section("    const int coord_block = coordinate_block", "    {\n        int rt0")
release = section("    if (lane < M * N &&", "        unsigned peer;")
print("""
#include <algorithm>
#include <cassert>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#define __host__
#define __device__
#define __forceinline__ inline
""")
print(section("constexpr int kMainBlocks =", "// ── WGMMA"))
print(section("constexpr int kStages =", "// Fused L4"))
print(section("#if TPOW_FIXED_COLUMNS\n// Logical CTAs", "template<int M, int N, bool HEAD = false>"))
print("""
alignas(128) int8_t x[kRows * 4096ull], w[4096 * 4096];
alignas(128) uint32_t bias[4096];
struct Block {
    // Tags 0..7 are X slices of 6144 B. Tags 8..9 are 32 KiB W panels.
    uintptr_t source[2][10]{};
    unsigned marked, actual, expected, waits, arrivals, members;
    uint32_t bank[512]{};
};
long long sources, stages, deliveries, bias_sends;

template<int M, int N, bool HEAD> void run(int blocks) {
    constexpr int width = M * N, kXPart = 48;
    const unsigned base = 0, ready = kStages * kStageBytes, empty = ready + 8 * kStages;
    struct Point { int x; } gridDim{blocks};
    for (int i = 0; i < 4096; ++i) bias[i] = i;
    for (int j = 0; j < blocks; j += width) {
        Block peers[width]{};
        for (int rank = 0; rank < width; ++rank) {
            Point blockIdx{j + rank};
            uint32_t *cached = peers[rank].bank;
""")
print(mapping)
print('            for (unsigned tid = 0; tid < 256; ++tid)')
print(section("    {\n        int rt0", "    __syncthreads();"))
print("""
        }
        for (unsigned iter = 0; iter < kTilesPerBlock; ++iter)
        for (unsigned step = 0; step < 16; ++step) {
            unsigned slot = step & 1u;
            for (auto& ps : peers)
                ps.marked = ps.actual = ps.expected = ps.waits = ps.arrivals = ps.members = 0;
            for (int rank = 0; rank < width; ++rank) {
                Point blockIdx{j + rank};
                auto& me = peers[rank];
                uint32_t *cached = me.bank;
""")
print(mapping)
print("""
                const unsigned tid = iter % 32u, elected = 1;
                auto __cvta_generic_to_shared = [&](const uint32_t *p) {
                    assert(p >= cached && p < cached + 512);
                    return kBiasOffset + 4u * unsigned(p - cached);
                };
                auto wait_stage = [&](unsigned addr, unsigned phase) {
                    assert(addr == empty + 8 * slot && phase == (((step + 14) / 2) & 1u));
                    ++me.waits;
                };
                auto expect = [&](unsigned addr, unsigned bytes) {
                    assert(addr == ready + 8 * slot);
                    ++me.arrivals;
                    me.expected += bytes;
                };
                auto send = [&](unsigned dst, const void* p, unsigned bar, unsigned bytes, unsigned mask) {
                    ++sources;
                    auto src = uintptr_t(p);
                    assert(src % 128 == 0 && dst % (dst >= kBiasOffset ? 16 : 128) == 0);
                    assert(bar == ready + 8 * slot && bar % 8 == 0);
                    assert((mask >> width) == 0 && (mask & (1u << rank)));
                    for (int r = 0; r < width; ++r) if (mask & (1u << r)) {
                        auto& dest = peers[r];
                        ++deliveries;
                        dest.actual += bytes;
                        if (dst >= kBiasOffset) {
                            ++bias_sends;
                            assert(dst == kBiasOffset || dst == kBiasOffset + 1024);
                            assert(bytes == 1024 && step == 2 && r == rank);
                            assert(src >= uintptr_t(bias) && src + bytes <= uintptr_t(bias) + sizeof(bias));
                            auto bw = static_cast<const uint32_t*>(p);
                            std::copy(bw, bw + 256, dest.bank + (dst - kBiasOffset) / 4);
                            continue;
                        }
                        assert(dst >= slot * kStageBytes && dst + bytes <= (slot + 1) * kStageBytes);
                        unsigned d = dst - slot * kStageBytes, half = d / kPanelBytes, off = d % kPanelBytes;
                        auto tag = [&](unsigned bit, uintptr_t ptr) {
                            assert(bit < 10 && !(dest.marked & (1u << bit)));
                            dest.marked |= 1u << bit;
                            dest.source[slot][bit] = ptr;
                        };
                        if (off < kXPanelBytes) {
                            assert(off % 6144 == 0 && bytes % 6144 == 0 && off + bytes <= kXPanelBytes);
                            assert(src >= uintptr_t(x) && src + bytes <= uintptr_t(x) + sizeof(x));
                            for (unsigned q = 0; q < bytes; q += 6144)
                                tag(4 * half + (off + q) / 6144, src + q);
                        } else {
                            assert(off == kXPanelBytes && bytes == 32768);
                            assert(src >= uintptr_t(w) && src + bytes <= uintptr_t(w) + sizeof(w));
                            tag(8 + half, src);
                        }
                    }
                };
""")
print(body)
print('                issue(iter, step);')
print('                for (int lane = 0; lane < 32; ++lane)')
print(release, '++peers[lane].members; }')
print(r"""
            }
            for (int rank = 0; rank < width; ++rank) {
                ++stages;
                auto& ps = peers[rank];
                assert(ps.members == M + N - 1);
                assert(ps.arrivals == 1 && ps.waits == unsigned(iter > 0 || step >= 2));
                assert(ps.expected == ps.actual);
                int rt, col, kp, bank;
                bool sr, sc;
                stream_tile_coords<M, N>(coordinate_block<M, N>(j + rank, blocks),
                                          int(iter), rt, col, kp, bank, sr, sc);
                int panel = ((int(step) ^ (iter % 2 ? 14 : 0)) * 2 + kp) % 32;
                assert(panel >= 0 && panel < 31);
                unsigned xmask = sr && (step == 0 || (!HEAD && step == 1)) ? 0u : 255u;
                unsigned wmask = sc && step < 2 ? 0u : 768u;
                assert(ps.marked == (xmask | wmask));
                for (int half = 0; half < 2; ++half) {
                    auto xp = x + size_t(rt / 2) * 384 * 4096 + size_t(panel + half) * 384 * 128
                                + (rt % 2) * 192 * 128;
                    auto wp = w + size_t(panel + half) * 4096 * 128 + size_t(col) * 128;
                    for (int q = 0; q < 4; ++q)
                        assert(ps.source[slot][half * 4 + q] == uintptr_t(xp) + q * 6144);
                    assert(ps.source[slot][8 + half] == uintptr_t(wp));
                }
                if (step == 15) {
                    for (int k = 0; k < 256; ++k)
                        assert(ps.bank[bank * 256 + k] == unsigned(col + k));
                    if (HEAD) for (int q = 0; q < 8; ++q) ps.source[1][q] = 0;
                }
            }
        }
    }
}

template<int N, bool HEAD> void split(int main = 112, int mid = 0) {
    for (bool share_w : {false, true}) {
        run<2, N, HEAD>(main);
        if (mid) run<2, 4, HEAD>(mid);
        if (share_w) run<2, 1, HEAD>(132 - main - mid);
        else run<1, 2, HEAD>(132 - main - mid);
    }
}
int main() {
    split<8, false>(); split<8, true>();
    split<4, false>(); split<4, true>();
#if TPOW_FIXED_COLUMNS
    split<8, false>(112, 8); split<8, true>(112, 8);
    split<8, false>(128);    split<8, true>(128);
#endif
    printf("fixed=%d block stages %lld source ops %lld deliveries %lld bias sends %lld OK\n",
           TPOW_FIXED_COLUMNS, stages, sources, deliveries, bias_sends);
}
""")
PY
for fixed in 0 1; do
    g++ -O2 -std=c++17 -fsanitize=bounds,undefined -fno-sanitize-recover=all \
        -DTPOW_FIXED_COLUMNS=$fixed "$tmp/check.cpp" -o "$tmp/check"
    "$tmp/check"
done
```

With the vertical-tail kernels on 2026-12-17, the counts were

| Fixed columns | Block stages | Source operations | Deliveries | Bias refreshes |
|---|---:|---:|---:|---:|
| Off | 2,162,688 | 5,286,248 | 19,067,296 | 128 |
| On | 4,325,376 | 9,527,920 | 39,428,928 | 256 |

The address check requires 128-byte alignment for panel destinations.
The unswizzled bias copy uses the 16-byte alignment requirement for a
one-dimensional bulk copy in the [CUDA Programming Guide, Table 24](https://docs.nvidia.com/cuda/cuda-programming-guide/04-special-topics/async-copies.html).

# Exhaustive host check for both side multicast layouts

Run the following Bash block from the benchmark root. It extracts the tile
mapping, transfer choices, K permutation and barrier byte count directly
from `tpow_solver.cu`. It enumerates both schedules, both main cluster
sizes (`2x8` and portable `2x4`), both epilogues (`HEAD=0,1`), both side
cluster orientations (`1x2` and `2x1`), and all candidate physical splits (`112+0+20`,
`112+8+12`, `128+0+4`). Each shared slot is tagged by its logical operand.
A skipped transfer must find a matching tag, and the final layer invalidates
the slot borrowed for `W5` and partial sums. The [transfer check](transfer-checks.md)
additionally verifies the actual address expressions and destination masks.

```bash
set -euo pipefail
solver=solvers/h100-nvl/tpow_solver.cu
temp=$(mktemp -d)
trap 'rm -f "$temp/check" "$temp/check.cpp" && rmdir "$temp"' EXIT
{
cat <<'CPP'
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <set>
#define __host__
#define __device__
#define __forceinline__ inline
CPP
sed -n '/^constexpr int kMainBlocks =/,/^\/\/ ── WGMMA/p
        /^constexpr int kStages =/,/^constexpr int kSmem /p
        /^#if TPOW_FIXED_COLUMNS$/,/^template<int M, int N, bool HEAD/{
            /^template<int M, int N, bool HEAD/q
            p
        }' "$solver"
cat <<'CPP'
struct Tile { int rt, col, phase, slot; bool same_row, same_col; };
template<int M, int N> Tile lookup(int b, int it) {
    Tile d{};
    stream_tile_coords<M, N>(b, it, d.rt, d.col, d.phase, d.slot, d.same_row, d.same_col);
    const uint32_t tc = pack_tile_coords<M, N>(b, it);
    assert(int(tc & 2047u) == d.rt);
    assert(int((tc >> 3) & 0xF00u) == d.col);
    assert(int((tc >> 12) & 24u) == d.phase);
    assert(int((tc >> 17) & 1u) == d.slot);
    assert(((tc & (1u << 18)) != 0u) == d.same_row);
    assert(((tc & (1u << 19)) != 0u) == d.same_col);
    return d;
}
int seen[kRows / 192][16];
std::set<int> strips[kTilesPerBlock];
long long send_w, send_x_kib, send_bias;
template<int M, int N, bool HEAD> void grid(int blocks) {
    constexpr int width = M * N;
    assert(blocks > 0 && blocks % width == 0);
    for (int local = 0; local < blocks; ++local) {
        const int b = coordinate_block<M, N>(local, blocks);
        assert(b % width == local % width);
        assert(b >= 0 && b < ((width == 2) ? kSideBlocks : 128));
        constexpr int tail_span = 32 / M;
        const bool tail = (width == 2) && (b >= 16);
        int bias[2] = {-1, -1}, ws[2] = {-1, -1}, xs[2] = {-1, -1};
        bias[0] = lookup<M, N>(b, 0).col;
        const int second_it = TPOW_FIXED_COLUMNS ? (tail ? tail_span : 0) : (tail ? tail_span : 1);
        if (second_it > 0) bias[1] = lookup<M, N>(b, second_it).col;
        for (unsigned it = 0; it < unsigned(kTilesPerBlock); ++it) {
            Tile d = lookup<M, N>(b, int(it));
            assert(0 <= d.rt && d.rt < kRows / 192);
            if constexpr (M == 2) assert(d.rt % 2 == local % 2);
            assert(d.col >= 0 && d.col < 4096 && d.col % 256 == 0);
            assert(d.slot == 0 || d.slot == 1);
            ++seen[d.rt][d.col / 256];
            strips[it].insert(d.rt / 2);
            if (it) {
                Tile prev = lookup<M, N>(b, int(it - 1));
                assert(d.same_row == (prev.rt == d.rt));
                assert(d.same_col == (prev.col == d.col));
                if (tail && !d.same_col) assert(d.slot != prev.slot);
            } else assert(!d.same_row && !d.same_col);
            assert(!(d.same_row && d.same_col));
            for (int pr = 0; pr < width; ++pr) {
                const int peer = b / width * width + pr;
                Tile p = lookup<M, N>(peer, int(it));
                assert(p.phase == d.phase && p.same_row == d.same_row && p.same_col == d.same_col);
                if (pr % M == local % M) assert(p.rt == d.rt);
                if (pr / M == local / M % N) assert(p.col == d.col);
            }
            unsigned mask = 0;
            const int k_phase = d.phase;
            const bool same_row = d.same_row, same_col = d.same_col;
            for (unsigned t = 0; t < 16; ++t) {
CPP
sed -n '/^            const bool reuse_x =/,/fetch_bias ? unsigned(kBiasBytes)/p
        /^            const int kt =/,/^            const int panel =/p' "$solver"
cat <<'CPP'
                assert(0 <= panel && panel < 32 && panel % 2 == 0);
                mask |= 3u << panel;
                int w = d.col + panel, x = d.rt * 32 + panel;
                if (reuse_w) assert(ws[t & 1] == w);
                else { ws[t & 1] = w; send_w += (M == 1 ? 2 : 1); }
                if (reuse_x) assert(xs[t & 1] == x);
                else { xs[t & 1] = x; send_x_kib += 48 / N; }
                if (fetch_bias) { bias[d.slot] = d.col; ++send_bias; }
                const int start = (d.rt / 2 * 32 + panel) * 384 + d.rt % 2 * 192;
                assert(start >= 0 && start + 384 + 192 <= kRows * 32);
                unsigned incoming = 0;
                if constexpr (M == 1 && N == 2) {
                    if (!reuse_x) incoming += 2 * 24576;
                    if (!reuse_w) incoming += 2 * 32768;
                } else {
                    for (int s = 0; s < width; ++s) {
                        if (!reuse_w && s / M == local / M % N) incoming += 32768;
                        if (!reuse_x && s % M == local % M) incoming += 49152 / N;
                    }
                }
                assert(tx_bytes == incoming + 1024u * unsigned(fetch_bias));
            }
            assert(mask == ~0u && bias[d.slot] == d.col);
            if (HEAD) xs[1] = -1;
        }
    }
}
template<int N, bool HEAD> void check_split(int main, int middle, bool share_w) {
    send_w = send_x_kib = send_bias = 0;
    const int side = kMainBlocks + kSideBlocks - main - middle;
    grid<2, N, HEAD>(main);
    if (middle) grid<2, 4, HEAD>(middle);
    if (share_w) grid<2, 1, HEAD>(side);
    else grid<1, 2, HEAD>(side);
    for (auto& row : seen) for (int& v : row) { assert(v == 1); v = 0; }
    unsigned count = 0;
    for (auto& layer : strips) { count += layer.size(); layer.clear(); }
    printf("fixed=%d N=%d head=%d split=%d+%d+%d side=%c W sends=%lld X KiB=%lld tail biases=%lld strips=%u\n",
           TPOW_FIXED_COLUMNS, N, HEAD, main, middle, side, share_w ? 'W' : 'X',
           send_w, send_x_kib, send_bias, count);
}
template<int N, bool HEAD> void check(int main=kMainBlocks, int middle=0) {
    check_split<N,HEAD>(main, middle, false);
    check_split<N,HEAD>(main, middle, true);
}
int main() {
    check<8, false>(); check<8, true>();
    check<4, false>(); check<4, true>();
#if TPOW_FIXED_COLUMNS
    check<8, false>(112, 8); check<8, true>(112, 8);
    check<8, false>(128);    check<8, true>(128);
#endif
}
CPP
} >"$temp/check.cpp"
for fixed in 0 1; do
    g++ -std=c++17 -O2 -Wall -Wextra -fsanitize=undefined,bounds -fno-sanitize-recover=all \
        -DTPOW_FIXED_COLUMNS=$fixed "$temp/check.cpp" -o "$temp/check"
    "$temp/check"
done
```

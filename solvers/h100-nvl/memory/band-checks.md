# Exhaustive host check for the four-strip schedule

Run the following Bash block from the benchmark root. It takes the tile
mapping, transfer choices, K permutation and barrier byte count directly
from `tpow_solver.cu`. It enumerates both schedules, both supported main
cluster sizes, both epilogues and the side grid. Each shared slot is
tagged by its logical operand. A skipped transfer must find a matching
tag. The final layer invalidates the slot used for W5 and partial sums.

The test checks static data flow. Only a GPU run can test the timing of
remote arrivals, stream dependencies, proxy fences and barrier phases.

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
# Extract the exact grid constants and host/device coordinate functions.
sed -n '/^constexpr int kMainBlocks =/,/^\/\/ ── WGMMA/p
        /^constexpr int kStages =/,/^constexpr int kSmem /p
        /^#if TPOW_FIXED_COLUMNS$/,/^template<int M, int N, bool HEAD/{
            /^template<int M, int N, bool HEAD/q
            p
        }' "$solver"
cat <<'CPP'
struct Tile { int rt, col, phase, slot; bool same_row, same_col; };
template<int N> Tile lookup(int b, int it) {
    Tile d{};
    stream_tile_coords<N>(b,it,d.rt,d.col,d.phase,d.slot,d.same_row,d.same_col);
    return d;
}
int seen[kRows / 192][16];
std::set<int> strips[kTilesPerBlock];
int send_w, send_x_kib, send_bias;
template<int N, bool HEAD> void grid() {
    constexpr int width = N * 2;
    constexpr int blocks = N == 1 ? kSideBlocks : kMainBlocks;
    for (int b = 0; b < blocks; ++b) {
        const bool tail = N == 1 && b >= 16;
        int bias[2] = {-1,-1}, ws[2] = {-1,-1}, xs[2] = {-1,-1};
        if (!tail) {
#if TPOW_FIXED_COLUMNS
            const int logical = b + (N == 1 ? kMainBlocks : 0);
            bias[0] = ((logical / 2) & 15) * 256;
#else
            bias[0] = (N == 1 || b >= 96 ? b/2 % 8 : b/2 % 16) * 256;
            bias[1] = N == 1 || b >= 96 ? bias[0] + 2048 : bias[0];
#endif
        }
        for (int it = 0; it < kTilesPerBlock; ++it) {
            Tile d = lookup<N>(b,it);
            assert(0 <= d.rt && d.rt < kRows / 192 && d.rt % 2 == b % 2);
            assert(d.col >= 0 && d.col < 4096 && d.col % 256 == 0);
            assert(d.slot == 0 || d.slot == 1);
            ++seen[d.rt][d.col / 256];
            strips[it].insert(d.rt / 2);
            if (it) {
                Tile prev = lookup<N>(b,it-1);
                assert(d.same_row == (prev.rt == d.rt));
                assert(d.same_col == (prev.col == d.col));
                if (tail && !d.same_col) assert(d.slot != prev.slot);
            } else assert(!d.same_row && !d.same_col);
            assert(!(d.same_row && d.same_col));
            for (int peer = b / width * width; peer < (b / width + 1) * width; ++peer) {
                Tile p = lookup<N>(peer,it);
                assert(p.rt / 2 == d.rt / 2 && p.phase == d.phase);
                assert(p.same_row == d.same_row && p.same_col == d.same_col);
                assert(p.col == d.col / (256*N) * (256*N) + peer/2 % N * 256);
            }
            unsigned mask = 0;
            const int k_phase = d.phase;
            const bool same_row = d.same_row, same_col = d.same_col;
            for (unsigned t = 0; t < 16; ++t) {
CPP
# Also exercise the actual skip decisions, byte credits and K permutation.
sed -n '/^            const bool reuse_x =/,/fetch_bias ? unsigned(kBiasBytes)/p
        /^            const int kt =/,/^            const int panel =/p' "$solver"
cat <<'CPP'
                assert(0 <= panel && panel < 32 && panel % 2 == 0);
                mask |= 3u << panel;
                int w = d.col + panel, x = d.rt * 32 + panel;
                if (reuse_w) assert(ws[t & 1] == w);
                else { ws[t & 1] = w; ++send_w; }
                if (reuse_x) assert(xs[t & 1] == x);
                else { xs[t & 1] = x; send_x_kib += 48 / N; }
                if (fetch_bias) { bias[d.slot] = d.col; ++send_bias; }
                const int start = (d.rt / 2 * 32 + panel) * 384 + d.rt % 2 * 192;
                assert(start >= 0 && start + 384 + 192 <= kRows * 32);
                // Sum all incoming multicast slices and the optional bias.
                unsigned incoming = 0;
                for (int s = 0; s < width; ++s) {
                    if (!reuse_w && s/2 == b/2 % N) incoming += 32768;
                    if (!reuse_x && s%2 == b%2) incoming += 49152 / N;
                }
                assert(tx_bytes == incoming + 1024 * unsigned(fetch_bias));
            }
            assert(mask == ~0u && bias[d.slot] == d.col);
            if (HEAD) xs[1] = -1;
        }
    }
}
template<int N, bool HEAD> void check() {
    send_w = send_x_kib = send_bias = 0;
    grid<N,HEAD>();
    grid<1,HEAD>();
    for (auto& row : seen) for (int& v : row) { assert(v == 1); v = 0; }
    unsigned count = 0;
    for (auto& layer : strips) { count += layer.size(); layer.clear(); }
    printf("fixed=%d N=%d head=%d W sends=%d X KiB=%d tail biases=%d strips=%u\n",
           TPOW_FIXED_COLUMNS,N,HEAD,send_w,send_x_kib,send_bias,count);
}
int main() {
    check<8,false>(); check<8,true>();
    check<4,false>(); check<4,true>();
}
CPP
} >"$temp/check.cpp"
for fixed in 0 1; do
    g++ -std=c++17 -O2 -Wall -Wextra -fsanitize=undefined,bounds -fno-sanitize-recover=all \
        -DTPOW_FIXED_COLUMNS=$fixed "$temp/check.cpp" -o "$temp/check"
    "$temp/check"
done
```

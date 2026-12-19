#pragma once
#include <stdint.h>

// 5-layer L2-resident 4,096-wide .and.popc channel ordering:
//   1. row_popcounts_layer + bmma_dist4096_u16 (exact uint16 Hamming matrix, 32 MiB aliased in S.act_pool)
//   2. walk4096_4head (4-head lockstep Longshore lag-aware walk across 32 starts in 1,024 steps)
//   3. elect4096 (selects lowest 7:6:6 cost 4,096-bijection)
//   4. tour4096::prices + orient (Tillerhead 64-state D4 Viterbi quad orientation)
//   5. ripple::cuts + pack (exact DP non-overlapping 2-opt segment reversals, PR #358)
// Adapted from @newjordan (PR #345 Wharf, PR #358 Ripple, PR #362 Longshore) and @0x471 (.and.popc).
namespace tour4096 {

struct Link { unsigned local, lag; };

__device__ __forceinline__ unsigned pos(unsigned pose, unsigned k) {
    return (pose + ((pose & 4u) ? 4u - k : k)) & 3u;
}

__global__ void __launch_bounds__(256)
row_popcounts_layer(const int8_t* __restrict__ raw, uint16_t* __restrict__ ones, unsigned u4_per_row) {
    const unsigned row = blockIdx.x * 8u + (threadIdx.x >> 5);
    const unsigned lane = threadIdx.x & 31u;
    const uint4* src = reinterpret_cast<const uint4*>(raw) + size_t(row) * u4_per_row;
    unsigned sum = 0;
    if (u4_per_row == 4u) {
        if (lane < 4u) {
            const uint4 v = src[lane];
            sum = __popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w);
        }
    } else {
        #pragma unroll
        for (unsigned i = 0; i < 8u; ++i) {
            const uint4 v = src[32u * i + lane];
            sum += __popc(v.x) + __popc(v.y) + __popc(v.z) + __popc(v.w);
        }
    }
    sum = __reduce_add_sync(0xffffffffu, sum);
    if (!lane) ones[row] = uint16_t(sum);
}

// Chunks == 32 for W1..W4 (4096 B = 32768 bits), Chunks == 1 for W0 (64 B = 512 bits).
template<int Chunks>
__global__ void __launch_bounds__(128)
bmma_dist4096_u16(const int8_t* __restrict__ packed, const uint16_t* __restrict__ ones,
                  uint16_t* __restrict__ raw_d) {
    if (blockIdx.x > blockIdx.y) return;
    __shared__ __align__(16) uint32_t sA[64][36];
    __shared__ __align__(16) uint32_t sB[64][36];
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
    const int wy = warp >> 1, wx = warp & 1;
    const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
    int acc[2][4][4] = {};
    const int g = lane >> 2, t = lane & 3;
    const uint4* wp = reinterpret_cast<const uint4*>(packed);
    constexpr int kU4PerRow = (Chunks == 1) ? 4 : 256;
    constexpr int kKSteps = (Chunks == 1) ? 2 : 4;
    for (int p = 0; p < Chunks; ++p) {
        if constexpr (Chunks == 1) {
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                const int idx = tid + i * 128;
                const int r = idx >> 2, c = idx & 3;
                reinterpret_cast<uint4*>(sA[r])[c] = wp[size_t(row0 + r) * kU4PerRow + c];
                reinterpret_cast<uint4*>(sB[r])[c] = wp[size_t(col0 + r) * kU4PerRow + c];
            }
        } else {
            #pragma unroll
            for (int i = 0; i < 4; ++i) {
                const int idx = tid + i * 128;
                const int r = idx >> 3, c = idx & 7;
                reinterpret_cast<uint4*>(sA[r])[c] = wp[size_t(row0 + r) * kU4PerRow + p * 8 + c];
                reinterpret_cast<uint4*>(sB[r])[c] = wp[size_t(col0 + r) * kU4PerRow + p * 8 + c];
            }
        }
        __syncthreads();
        #pragma unroll
        for (int k = 0; k < kKSteps; ++k) {
            const int kw = k * 8 + t;
            uint32_t b0[4], b1[4];
            #pragma unroll
            for (int nj = 0; nj < 4; ++nj) {
                const int br = wx * 32 + nj * 8 + g;
                b0[nj] = sB[br][kw];
                b1[nj] = sB[br][kw + 4];
            }
            #pragma unroll
            for (int mi = 0; mi < 2; ++mi) {
                const int ar = wy * 32 + mi * 16 + g;
                const uint32_t a0 = sA[ar][kw], a1 = sA[ar + 8][kw];
                const uint32_t a2 = sA[ar][kw + 4], a3 = sA[ar + 8][kw + 4];
                #pragma unroll
                for (int nj = 0; nj < 4; ++nj) {
                    int* d = acc[mi][nj];
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 800)
                    asm volatile("mma.sync.aligned.m16n8k256.row.col.s32.b1.b1.s32.and.popc "
                                 "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};"
                                 : "+r"(d[0]), "+r"(d[1]), "+r"(d[2]), "+r"(d[3])
                                 : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0[nj]), "r"(b1[nj]));
#else
                    (void)d; (void)a0; (void)a1; (void)a2; (void)a3;
#endif
                }
            }
        }
        __syncthreads();
    }
    #pragma unroll
    for (int mi = 0; mi < 2; ++mi) {
        #pragma unroll
        for (int nj = 0; nj < 4; ++nj) {
            const int r0 = row0 + wy * 32 + mi * 16 + g;
            const int c0 = col0 + wx * 32 + nj * 8 + t * 2;
            const int a = ones[r0], b = ones[r0 + 8];
            const int x = ones[c0], y = ones[c0 + 1];
            const uint16_t d0 = uint16_t(a + x - 2 * acc[mi][nj][0]);
            const uint16_t d1 = uint16_t(a + y - 2 * acc[mi][nj][1]);
            const uint16_t d2 = uint16_t(b + x - 2 * acc[mi][nj][2]);
            const uint16_t d3 = uint16_t(b + y - 2 * acc[mi][nj][3]);
            if (r0 >= c0)     { raw_d[size_t(r0) * 4096u + c0]     = raw_d[size_t(c0) * 4096u + r0]     = d0; }
            if (r0 >= c0 + 1) { raw_d[size_t(r0) * 4096u + c0 + 1] = raw_d[size_t(c0 + 1) * 4096u + r0] = d1; }
            if (r0 + 8 >= c0) { raw_d[size_t(r0 + 8) * 4096u + c0] = raw_d[size_t(c0) * 4096u + r0 + 8] = d2; }
            if (r0 + 8 >= c0 + 1) {
                raw_d[size_t(r0 + 8) * 4096u + c0 + 1] = raw_d[size_t(c0 + 1) * 4096u + r0 + 8] = d3;
            }
        }
    }
}

// 4-head lockstep Longshore lag-aware walk: builds a full 4,096-wide bijection (4 x 1,024 strips)
// in 1,024 steps using L2-resident 32 MiB raw_d with <= 64 registers/thread (0 spills).
__global__ void __launch_bounds__(512, 1)
walk4096_4head(const uint16_t* __restrict__ raw_d, uint16_t* __restrict__ walks_out,
               uint32_t* __restrict__ scores_out) {
    const unsigned k = blockIdx.x; // 0..31
    const unsigned t = threadIdx.x; // 0..511 (owns 8 columns: 8*t .. 8*t+7)
    const unsigned warp = t >> 5, lane = t & 31u;
    const uint4* d_u4 = reinterpret_cast<const uint4*>(raw_d);
    uint16_t* walk_k = walks_out + size_t(k) * 4096u;

    __shared__ uint32_t s_vote[4][16];
    __shared__ uint32_t s_win[4];
    __shared__ uint16_t s_ring[4][8];
    __shared__ uint32_t s_sum[16];

    uint8_t used = 0u;
    unsigned cur[4];
    #pragma unroll
    for (unsigned h = 0; h < 4u; ++h) {
        cur[h] = (128u * k + 1024u * h) & 4095u;
        if ((cur[h] >> 3) == t) used |= uint8_t(1u << (cur[h] & 7u));
        if (!t) {
            walk_k[h * 1024u] = uint16_t(cur[h]);
            s_ring[h][0] = uint16_t(cur[h]);
        }
    }
    __syncthreads();

    unsigned sum = 0u;
    const unsigned near_mult = 2u + (k & 1u);

    const uint32_t base_col = t * 8u;
    auto pick_local = [&](const uint4& av, const uint4& bv, uint32_t mn, uint32_t ml, uint8_t u_mask) -> uint32_t {
        if (u_mask == 0xffu) return 0xffffffffu;
        const uint32_t x[4] = {av.x, av.y, av.z, av.w};
        const uint32_t y[4] = {bv.x, bv.y, bv.z, bv.w};
        uint32_t best = 0xffffffffu;
        #pragma unroll
        for (unsigned j = 0; j < 8u; ++j) {
            if (!(u_mask & (1u << j))) {
                const uint32_t sh = 16u * (j & 1u);
                const uint32_t dn = (x[j >> 1] >> sh) & 65535u;
                const uint32_t dl = (y[j >> 1] >> sh) & 65535u;
                uint32_t bid = dn * mn + (base_col + j);
                bid += dl * ml;
                if (bid < best) best = bid;
            }
        }
        return best;
    };

    #pragma unroll 1
    for (unsigned i = 1; i < 1024u; ++i) {
        uint4 a[4], b[4];
        const unsigned lag_slot = i & 7u;
        const uint32_t mn = (near_mult * (6u + (i & 1u))) << 12;
        const uint32_t ml = (i >= 8u) ? (6u << 12) : 0u;
        #pragma unroll
        for (unsigned h = 0; h < 4u; ++h) {
            a[h] = d_u4[size_t(cur[h]) * 512u + t];
            b[h] = (i >= 8u) ? d_u4[size_t(s_ring[h][lag_slot]) * 512u + t] : make_uint4(0u, 0u, 0u, 0u);
        }
        #pragma unroll
        for (unsigned h = 0; h < 4u; ++h) {
            const uint32_t wmin = __reduce_min_sync(0xffffffffu, pick_local(a[h], b[h], mn, ml, used));
            if (!lane) s_vote[h][warp] = wmin;
        }
        __syncthreads();
        if (warp < 4u) {
            const uint32_t v = (lane < 16u) ? s_vote[warp][lane] : 0xffffffffu;
            const uint32_t wmin = __reduce_min_sync(0xffffffffu, v);
            if (!lane) s_win[warp] = wmin;
        }
        __syncthreads();

        unsigned c[4] = {s_win[0] & 4095u, s_win[1] & 4095u, s_win[2] & 4095u, s_win[3] & 4095u};
        const bool distinct = (c[0] != c[1]) && (c[0] != c[2]) && (c[0] != c[3]) &&
                              (c[1] != c[2]) && (c[1] != c[3]) && (c[2] != c[3]);
        if (!distinct) {
            // Rare (<0.5%) collision: commit head 0, then re-pick heads 1..3 from already-loaded registers.
            if ((c[0] >> 3) == t) used |= uint8_t(1u << (c[0] & 7u));
            #pragma unroll 1
            for (unsigned h = 1u; h < 4u; ++h) {
                const uint32_t wmin = __reduce_min_sync(0xffffffffu, pick_local(a[h], b[h], mn, ml, used));
                if (!lane) s_vote[0][warp] = wmin;
                __syncthreads();
                if (warp == 0u) {
                    const uint32_t v = (lane < 16u) ? s_vote[0][lane] : 0xffffffffu;
                    const uint32_t gmin = __reduce_min_sync(0xffffffffu, v);
                    if (!lane) s_win[h] = gmin;
                }
                __syncthreads();
                c[h] = s_win[h] & 4095u;
                if ((c[h] >> 3) == t) used |= uint8_t(1u << (c[h] & 7u));
            }
        } else {
            #pragma unroll
            for (unsigned h = 0; h < 4u; ++h) {
                if ((c[h] >> 3) == t) used |= uint8_t(1u << (c[h] & 7u));
            }
        }

        const unsigned nw = 6u + (i & 1u);
        #pragma unroll
        for (unsigned h = 0; h < 4u; ++h) {
            if ((c[h] >> 3) == t) {
                const unsigned j = c[h] & 7u;
                const uint32_t xw = (j < 4u) ? ((j < 2u) ? a[h].x : a[h].y) : ((j < 6u) ? a[h].z : a[h].w);
                const uint32_t yw = (j < 4u) ? ((j < 2u) ? b[h].x : b[h].y) : ((j < 6u) ? b[h].z : b[h].w);
                const unsigned dn = (xw >> (16u * (j & 1u))) & 65535u;
                const unsigned dl = (i >= 8u) ? ((yw >> (16u * (j & 1u))) & 65535u) : 0u;
                sum += nw * dn + 6u * dl;
                walk_k[h * 1024u + i] = uint16_t(c[h]);
            }
            if (!t) s_ring[h][lag_slot] = uint16_t(c[h]);
            cur[h] = c[h];
        }
        __syncthreads();
    }

    sum = __reduce_add_sync(0xffffffffu, sum);
    if (!lane) s_sum[warp] = sum;
    __syncthreads();
    if (warp == 0u) {
        const unsigned total = __reduce_add_sync(0xffffffffu, lane < 16u ? s_sum[lane] : 0u);
        if (!lane) scores_out[k] = total;
    }
}

__global__ void __launch_bounds__(256)
elect4096(const uint32_t* __restrict__ scores, const uint16_t* __restrict__ walks,
          uint16_t* __restrict__ dst_perm) {
    const unsigned t = threadIdx.x;
    const unsigned a = scores[t & 31u];
    const unsigned low = __reduce_min_sync(0xffffffffu, a);
    const unsigned k = __ffs(__ballot_sync(0xffffffffu, low == a)) - 1u;
    const uint16_t* src = walks + size_t(k) * 4096u;
    for (unsigned i = t; i < 4096u; i += 256u) dst_perm[i] = src[i];
}

// Tillerhead 64-state D4 Viterbi quad orientation on 4 x 1,024-strips of a 4,096-wide bijection.
__global__ void __launch_bounds__(256)
prices(const uint16_t* __restrict__ raw_d, const uint16_t* __restrict__ path, Link* __restrict__ dst) {
    const unsigned group = blockIdx.y; // 0..3
    const unsigned q = blockIdx.x * 4u + (threadIdx.x >> 6);
    const unsigned t = threadIdx.x & 63u, a = t >> 3, b = t & 7u;
    const uint16_t* row = path + 1024u * group + 4u * q;
    auto edge = [&](int x, int y) {
        return unsigned(raw_d[size_t(row[x]) * 4096u + size_t(row[y])]);
    };
    unsigned old = 0, now = 0, hot = 0, lag = 0;
    #pragma unroll
    for (int k = 0; k < 4; ++k) {
        const int r = int(pos(b, k));
        if (q || k) {
            const int l = k ? int(pos(b, k - 1)) : int(pos(a, 3)) - 4;
            const unsigned w = edge(l, r);
            old += edge(k - 1, k);
            now += w;
            if (k & 1) hot += w;
        }
        if (q >= 2u) lag += edge(int(pos(a, k)) - 8, r);
    }
    const bool legal = now <= old && ((q != 0u && q != 255u) || b == 0u);
    dst[(group * 256u + q) * 64u + t] = {legal ? 6u * now + hot : 0xffffffffu, 6u * lag};
}

__global__ void __launch_bounds__(64)
orient(const Link* __restrict__ cost, uint16_t* __restrict__ path) {
    const unsigned t = threadIdx.x, u = t >> 3, v = t & 7u;
    cost += blockIdx.x * 256u * 64u;
    path += blockIdx.x * 1024u;
    __shared__ unsigned dp[2][64], bridge[64], pick[2];
    __shared__ unsigned char back[256][64], pose[256];
    constexpr unsigned inf = 1u << 30;
    dp[1][t] = 0;
    #pragma unroll 1
    for (unsigned q = 0; q < 256u; ++q) {
        const auto link = cost[q * 64u + t];
        bridge[t] = link.lag;
        __syncthreads();
        unsigned best = inf, choice = 0;
        #pragma unroll
        for (unsigned p = 0; p < 8u; ++p) {
            const unsigned z = dp[1u - (q & 1u)][8u * p + u] + bridge[8u * p + v];
            if (z < best) { choice = p; best = z; }
        }
        back[q][t] = static_cast<unsigned char>(choice);
        dp[q & 1u][t] = (link.local == 0xffffffffu || best == inf) ? inf : best + link.local;
        __syncthreads();
    }
    const unsigned z = dp[1][t];
    const unsigned best = __reduce_min_sync(0xffffffffu, z);
    const unsigned mask = __ballot_sync(0xffffffffu, z == best);
    if (!(t & 31u)) pick[t >> 5] = t + (__ffs(mask) - 1u);
    __syncthreads();
    if (!t) {
        unsigned j = dp[1][pick[0]] <= dp[1][pick[1]] ? pick[0] : pick[1];
        for (int q = 255; q >= 0; --q) {
            pose[q] = static_cast<unsigned char>(j & 7u);
            j = 8u * back[q][j] + (j >> 3);
        }
    }
    __syncthreads();
    for (unsigned q = t; q < 256u; q += 64u) {
        auto* p = reinterpret_cast<ushort4*>(path) + q;
        const ushort4 w = *p;
        auto at = [&](unsigned k) {
            const unsigned i = pos(pose[q], k);
            return i < 2u ? (i ? w.y : w.x) : (i == 2u ? w.z : w.w);
        };
        *p = make_ushort4(at(0), at(1), at(2), at(3));
    }
}

} // namespace tour4096

// Ripplecut (PR #358): 8-b SMEM-staged exact-DP non-overlapping parity-preserving 2-opt reversals per 1,024-strip.
namespace ripple {
struct CutsSmem {
    uint16_t dist[23][1024]; // 47,104 B: d(labels[b0 - 8 + r], labels[c]) for r in 0..22, c in 0..1023
    uint16_t labels[1024];   //  2,048 B
    uint16_t adj[1024];      //  2,048 B: d(labels[c - 1], labels[c])
    uint16_t lag8[1024];     //  2,048 B: d(labels[c - 8], labels[c])
    uint32_t partial[8][8];  //    256 B
};
constexpr int kCutsSmem = int(sizeof(CutsSmem)); // 53,504 B -> 4 CTAs/SM = 504/528 (< 1 wave on 132 SMs)

__global__ void __launch_bounds__(256, 4)
cuts(const uint16_t* __restrict__ raw_d, const uint16_t* __restrict__ path, unsigned* __restrict__ offers) {
    extern __shared__ __align__(16) unsigned char smem_raw[];
    auto& S = *reinterpret_cast<CutsSmem*>(smem_raw);
    const unsigned g = blockIdx.y, b0 = 10u + 8u * blockIdx.x, t = threadIdx.x;

    for (unsigned i = t; i < 1024u; i += 256u) S.labels[i] = path[g * 1024u + i];
    __syncthreads();

    for (unsigned i = t; i < 1024u; i += 256u) {
        S.adj[i]  = (i >= 1u) ? raw_d[size_t(S.labels[i - 1u]) * 4096u + S.labels[i]] : 0u;
        S.lag8[i] = (i >= 8u) ? raw_d[size_t(S.labels[i - 8u]) * 4096u + S.labels[i]] : 0u;
    }
    #pragma unroll 1
    for (int r = 0; r < 23; ++r) {
        const int p = int(b0) - 8 + r;
        if (p >= 0 && p < 1024) {
            const uint16_t* src = raw_d + size_t(S.labels[p]) * 4096u;
            #pragma unroll
            for (unsigned c = t; c < 1024u; c += 256u) S.dist[r][c] = src[S.labels[c]];
        }
    }
    __syncthreads();

    unsigned best[8] = {};
    #pragma unroll
    for (unsigned parity = 0; parity < 2u; ++parity) {
        const unsigned a_par = (b0 + parity) & 1u;
        for (unsigned a = 8u + a_par + 2u * t; a < b0 + 7u && a < 1016u; a += 512u) {
            const int ea = int(S.adj[a]);
            const unsigned gain_h_mult = 6u + a_par;
            #pragma unroll
            for (int kk = int(parity); kk < 8; kk += 2) {
                const unsigned b = b0 + unsigned(kk);
                if (b > 1016u || a >= b) continue;
                const int h = ea + int(S.adj[b]) - int(S.dist[kk + 7][a - 1u]) - int(S.dist[kk + 8][a]);
                if (h < 0) continue;
                int lag = 0;
                const int qlim = (int(b - a) < 8) ? int(b - a) : 8;
                for (int q = 0; q < qlim; ++q) {
                    const unsigned l = a - 8u + unsigned(q), x = a + unsigned(q);
                    lag += int(S.lag8[x]) + int(S.dist[kk + 15 - q][b - 1u - unsigned(q)])
                         - int(S.dist[kk + 7 - q][l]) - int(S.dist[kk + 15 - q][x]);
                }
                if (lag < 0) continue;
                const unsigned gain = gain_h_mult * unsigned(h) + 6u * unsigned(lag);
                if (gain) {
                    const unsigned cand = (gain << 10) | a;
                    if (cand > best[kk]) best[kk] = cand;
                }
            }
        }
    }

    const unsigned warp = t >> 5, lane = t & 31u;
    #pragma unroll
    for (int kk = 0; kk < 8; ++kk) {
        const unsigned wmax = __reduce_max_sync(0xffffffffu, best[kk]);
        if (!lane) S.partial[kk][warp] = wmax;
    }
    __syncthreads();
    if (warp < 8u && b0 + warp <= 1016u) {
        const unsigned gmax = __reduce_max_sync(0xffffffffu, S.partial[warp][lane & 7u]);
        if (!lane) offers[g * 1024u + b0 + warp] = gmax;
    }
}

__global__ void __launch_bounds__(256)
pack(const unsigned* __restrict__ offers, uint16_t* __restrict__ path) {
    const unsigned g = blockIdx.x, t = threadIdx.x;
    __shared__ unsigned offer[1024], dp[1024];
    __shared__ uint16_t pred[1024], old[1024];
    path += g * 1024u;
    for (unsigned b = t; b < 1024u; b += 256u) {
        old[b] = path[b];
        offer[b] = (b >= 10u && b <= 1016u) ? offers[g * 1024u + b] : 0u;
    }
    __syncthreads();
    if (!t) {
        unsigned best = 0u, head = 0u;
        for (unsigned b = 0u; b <= 1016u; ++b) {
            const unsigned e = offer[b];
            if (e) {
                const unsigned v = dp[(e & 1023u) - 8u] + (e >> 10);
                if (v > best) { best = v; head = b; }
            }
            dp[b] = best;
            pred[b] = uint16_t(head);
        }
    }
    __syncthreads();
    for (unsigned b = pred[1016]; b;) {
        const unsigned a = offer[b] & 1023u;
        for (unsigned j = a + t; j < b; j += 256u) path[j] = old[a + b - 1u - j];
        b = pred[a - 8u];
    }
}
} // namespace ripple

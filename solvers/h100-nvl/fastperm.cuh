#pragma once
// fastperm.cuh: shorter kernels for the row order search of W1..W4 and P0. They choose an order only; the outputs do not depend on it.
//  1. wgmma_dist_kernel: the same u8 distance matrix as bmma_dist_128x128_and_4096, byte for byte, by 1-bit wgmma on 192x256 tiles.
//  3. ring_kernel: the rings of 32 quads (phases 4 and 5 of par32), grown from both sides of the first quad: 15 steps instead of 30.
//  2. quadpack_kernel: the 4-cycle packing (phases 0..3 of par32) with every shared table replicated in shared memory.
#include <cuda_runtime.h>
#include <cuda.h>
#include <cstdint>
#include "fastperm_acc.inc"
namespace tpow_fast {

// ------------------------------------------------------------------ 1. distances
constexpr int kDA = 192 * 128, kDB = 256 * 128, kDStage = kDA + kDB;
template<int NS> constexpr int kDSmem = NS * kDStage + 64;

__device__ __forceinline__ void mb_init(uint32_t b, int n) { asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(b), "r"(n) : "memory"); }
__device__ __forceinline__ void mb_expect(uint32_t b, uint32_t bytes) {
    asm volatile("mbarrier.arrive.expect_tx.release.cta.shared::cta.b64 _, [%0], %1;" :: "r"(b), "r"(bytes) : "memory"); }
__device__ __forceinline__ void mb_wait(uint32_t b, uint32_t parity) {
    uint32_t ok;
    do { asm volatile("{\n.reg .pred p;\nmbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%1], %2;\nselp.u32 %0, 1, 0, p;\n}" : "=r"(ok) : "r"(b), "r"(parity) : "memory"); } while (!ok);
}
__device__ __forceinline__ void mb_arrive_remote(uint32_t b, uint32_t cta) {
    asm volatile("{\n.reg .b32 r;\nmapa.shared::cluster.u32 r, %0, %1;\nmbarrier.arrive.release.cluster.shared::cluster.b64 _, [r];\n}" :: "r"(b), "r"(cta) : "memory"); }

#define TPF_O4(c,i) "+r"(c[i]), "+r"(c[i+1]), "+r"(c[i+2]), "+r"(c[i+3])
#define TPF_O16(c,i) TPF_O4(c,i), TPF_O4(c,i+4), TPF_O4(c,i+8), TPF_O4(c,i+12)
#define TPF_O64(c,i) TPF_O16(c,i), TPF_O16(c,i+16), TPF_O16(c,i+32), TPF_O16(c,i+48)

// Grid (12, 16 * layers), clusters (CL, 1, 1). Tile (t, J): rows 256 J + 192 t + 0..191 modulo 4096 against rows 256 J + 0..255.
// Eleven tiles reach 2,112 rows; the pairs eight blocks of 256 apart need the twelfth, for one J of the two only. Both triangles are written.
// 184 tiles a matrix: the 920 of W1..W4 and W1 by columns take seven turns of 132 SMs, 960 would take eight.
// One launch serves W1 by columns (first in the order of the blocks) and W1..W4 by rows: `first` = 0 starts with the columns, 1 with the rows.
struct DistIn { alignas(64) CUtensorMap map[2]; uint8_t* dist[2]; const uint16_t* pop[2]; };   // [0]: rows, [1]: columns
template<int CL, int NS>
__global__ void __launch_bounds__(384, 1)
wgmma_dist_kernel(const __grid_constant__ DistIn in, const uint32_t* __restrict__ ready, uint32_t goal, int first) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    extern __shared__ __align__(1024) uint8_t sm[];
    const int tid = threadIdx.x, wg = tid >> 7, lane = tid & 31, wig = (tid >> 5) & 3;
    if (CL == 1 && blockIdx.x == 11 && (blockIdx.y & 8)) return;
    const int J = blockIdx.y & 15, matrix = int(blockIdx.y >> 4) + first, set = matrix == 0, layer = set ? 0 : matrix - 1, A0 = 256 * J + 192 * int(blockIdx.x);
    const uint32_t base = __cvta_generic_to_shared(sm), full = base + NS * kDStage, empty = full + 8 * NS;
    const int me = blockIdx.x % CL;
    const CUtensorMap* const map = &in.map[set];
    if (tid == 0) {
        // ready: the rows are still being written; this layer is complete when its count reaches the goal.
        if (ready != nullptr && layer != 0) { uint32_t v; do { asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(ready + layer) : "memory"); } while (int(v - goal) < 0); }
        #pragma unroll
        for (int s = 0; s < NS; ++s) { mb_init(full + 8 * s, 1); if (CL > 1) mb_init(empty + 8 * s, CL); }
        if constexpr (CL > 1) asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
        else asm volatile("fence.proxy.async;" ::: "memory");
    }
    __syncthreads();
    if (CL > 1) { asm volatile("barrier.cluster.arrive.release.aligned;\nbarrier.cluster.wait.acquire.aligned;" ::: "memory"); }
    auto load = [&](int p) {                             // thread 0 only
        const int s = p % NS; const uint32_t a = base + s * kDStage, b = a + kDA, bar = full + 8 * s;
        if (CL > 1 && p >= NS) mb_wait(empty + 8 * s, (p / NS - 1) & 1);
        mb_expect(bar, kDStage);
        #pragma unroll
        for (int i = 0; i < 3; ++i)
            asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes [%0], [%1, {%2, %3}], [%4];"
                :: "r"(a + i * 8192), "l"(map), "r"(p * 128), "r"(layer * 4096 + ((A0 + 64 * i) & 4095)), "r"(bar) : "memory");
        #pragma unroll
        for (int i = 0; i < 4 / CL; ++i) {
            const int k = me * (4 / CL) + i;
            if (CL == 1) asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes [%0], [%1, {%2, %3}], [%4];"
                :: "r"(b + k * 8192), "l"(map), "r"(p * 128), "r"(layer * 4096 + 256 * J + 64 * k), "r"(bar) : "memory");
            else asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster [%0], [%1, {%2, %3}], [%4], %5;"
                :: "r"(b + k * 8192), "l"(map), "r"(p * 128), "r"(layer * 4096 + 256 * J + 64 * k), "r"(bar), "h"(uint16_t((1 << CL) - 1)) : "memory");
        }
    };
    if (tid == 0) for (int p = 0; p < NS; ++p) load(p);
    int c[128];
    #pragma unroll
    for (int i = 0; i < 128; ++i) c[i] = 0;
    #pragma unroll 1
    for (int p = 0; p < 32; ++p) {
        const int s = p % NS;
        mb_wait(full + 8 * s, (p / NS) & 1);
        const uint32_t a = base + s * kDStage + wg * 8192, b = base + s * kDStage + kDA;
        constexpr uint64_t hi = (1ull << 62) | (64ull << 32) | (1ull << 16);
        const uint64_t da = hi | (a >> 4), db = hi | (b >> 4);
        asm volatile("wgmma.fence.sync.aligned;" ::: "memory");
        asm volatile("wgmma.mma_async.sync.aligned.m64n256k256.s32.b1.b1.and.popc " TPOW_ACC128 ", %128, %132, 1;\n"
                     "wgmma.mma_async.sync.aligned.m64n256k256.s32.b1.b1.and.popc " TPOW_ACC128 ", %129, %133, 1;\n"
                     "wgmma.mma_async.sync.aligned.m64n256k256.s32.b1.b1.and.popc " TPOW_ACC128 ", %130, %134, 1;\n"
                     "wgmma.mma_async.sync.aligned.m64n256k256.s32.b1.b1.and.popc " TPOW_ACC128 ", %131, %135, 1;\n"
                     : TPF_O64(c, 0), TPF_O64(c, 64)
                     : "l"(da), "l"(da + 2), "l"(da + 4), "l"(da + 6), "l"(db), "l"(db + 2), "l"(db + 4), "l"(db + 6));
        asm volatile("wgmma.commit_group.sync.aligned;" ::: "memory");
        asm volatile("wgmma.wait_group.sync.aligned 1;" ::: "memory");
        if (p >= 1 && p - 1 + NS < 32) {                 // all three warpgroups are done with slice p - 1
            __syncthreads();
            if (tid == 0) {
                if (CL > 1) { for (int i = 0; i < CL; ++i) mb_arrive_remote(empty + 8 * ((p - 1) % NS), i); }
                load(p - 1 + NS);
            }
        }
    }
    asm volatile("wgmma.wait_group.sync.aligned 0;" ::: "memory");
    __syncthreads();
    // Two padded byte tiles, one for each direction: 272 and 208 bytes a line keep the 32 lanes on different banks.
    constexpr int PA = 272, PB = 208, kT = 192 * PA;
    static_assert(kT + 256 * PB + 1024 <= NS * kDStage);
    uint8_t *ta = sm, *tb = sm + kT;
    uint16_t* sp = reinterpret_cast<uint16_t*>(sm + kT + 256 * PB);
    if (tid < 192) sp[256 + tid] = in.pop[set][layer * 4096 + ((A0 + tid) & 4095)];
    if (tid < 256) sp[tid] = in.pop[set][layer * 4096 + 256 * J + tid];
    __syncthreads();
    const int r = wg * 64 + wig * 16 + (lane >> 2), t2 = 2 * (lane & 3);
    const int p0 = sp[256 + r], p8 = sp[256 + r + 8];
    auto q8 = [](int v) -> uint32_t { const int q = (v - 15744) >> 2; return uint32_t(q < 0 ? 0 : (q > 255 ? 255 : q)); };
    #pragma unroll
    for (int j = 0; j < 32; ++j) {
        const int col = 8 * j + t2; const int b0 = sp[col], b1 = sp[col + 1];
        const uint32_t v0 = q8(p0 + b0 - 2 * c[4 * j]), v1 = q8(p0 + b1 - 2 * c[4 * j + 1]);
        const uint32_t v2 = q8(p8 + b0 - 2 * c[4 * j + 2]), v3 = q8(p8 + b1 - 2 * c[4 * j + 3]);
        *reinterpret_cast<uint16_t*>(ta + r * PA + col) = uint16_t(v0 | (v1 << 8));
        *reinterpret_cast<uint16_t*>(ta + (r + 8) * PA + col) = uint16_t(v2 | (v3 << 8));
        tb[col * PB + r] = uint8_t(v0); tb[(col + 1) * PB + r] = uint8_t(v1);
        tb[col * PB + r + 8] = uint8_t(v2); tb[(col + 1) * PB + r + 8] = uint8_t(v3);
    }
    __syncthreads();
    uint8_t* out = in.dist[set] + size_t(layer) * 4096u * 4096u;
    #pragma unroll
    for (int i = 0; i < 8; ++i) {
        const int e = tid + 384 * i;
        { const int y = e >> 4, x = (e & 15) * 16;
          *reinterpret_cast<uint4*>(out + size_t((A0 + y) & 4095) * 4096u + 256 * J + x) = *reinterpret_cast<const uint4*>(ta + y * PA + x); }
        { const int y = e / 12, x = (e % 12) * 16;
          *reinterpret_cast<uint4*>(out + size_t(256 * J + y) * 4096u + ((A0 + x) & 4095)) = *reinterpret_cast<const uint4*>(tb + y * PB + x); }
    }
    if constexpr (CL > 1) { asm volatile("barrier.cluster.arrive.release.aligned;\nbarrier.cluster.wait.acquire.aligned;" ::: "memory"); }
#endif
}

// The columns of one or more 4096x4096 matrices (blockIdx.y selects matrix) as rows, with their bit counts.
__global__ void __launch_bounds__(256)
column_rows_kernel(const int8_t* __restrict__ src, int8_t* __restrict__ dst, uint16_t* __restrict__ ones) {
    __shared__ __align__(16) uint32_t tile[512][9];
    src  += size_t(blockIdx.y) * 4096u * 4096u;
    dst  += size_t(blockIdx.y) * 4096u * 4096u;
    ones += size_t(blockIdx.y) * 4096u;
    const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31, first = blockIdx.x * 32, col = first + warp * 4, r = tid >> 1, h = tid & 1;
    const uint4* in = reinterpret_cast<const uint4*>(src) + (first >> 4) + h;
    uint32_t* out = reinterpret_cast<uint32_t*>(dst);
    uint32_t sum[4] = {0, 0, 0, 0};
    #pragma unroll 1
    for (int base = 0; base < 4096; base += 512) {
        uint4 v[4];
        #pragma unroll
        for (int j = 0; j < 4; ++j) v[j] = __ldg(in + size_t(base + 128 * j + r) * 256u);
        #pragma unroll
        for (int j = 0; j < 4; ++j) { uint32_t* t = tile[128 * j + r] + 4 * h; t[0] = v[j].x; t[1] = v[j].y; t[2] = v[j].z; t[3] = v[j].w; }
        __syncthreads();
        #pragma unroll
        for (int q = 0; q < 4; ++q) {
            const int y = 128 * q + 4 * lane;
            const uint32_t a = tile[y][warp], b = tile[y + 1][warp], c = tile[y + 2][warp], d = tile[y + 3][warp];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint32_t ab = __byte_perm(a, b, 0x40u + uint32_t(j) * 0x11u), cd = __byte_perm(c, d, 0x40u + uint32_t(j) * 0x11u), x = __byte_perm(ab, cd, 0x5410u);
                out[size_t(col + j) * 1024u + (base >> 2) + 32 * q + lane] = x; sum[j] += __popc(x);
            }
        }
        __syncthreads();
    }
    #pragma unroll
    for (int j = 0; j < 4; ++j) { const uint32_t t = __reduce_add_sync(~0u, sum[j]); if (lane == 0) ones[col + j] = uint16_t(t); }
}

// ------------------------------------------------------------------ 2. packing of the rows into 4-cycles
// One group = one matrix. NC blocks a group, resident together. Each block holds the short lists of all 4,096 rows, the taken flags, the
// prices and the quads found so far in its own shared memory and settles the conflicts itself, so that a round costs two group barriers.
constexpr int kLMax = 96, kSub = 64;
constexpr int kTriRows = 3, kTriN = 32 * kTriRows;      // 96 triples find the same quality as all 224 with a + c + d <= 10
struct Tri { uint16_t v[kTriN]; };
constexpr Tri make_tri() {                               // (a, c, d) ranks with a != c, by rising sum
    Tri t{}; int n = 0;
    for (int s = 0; s <= 21; ++s) for (int a = 0; a < 8; ++a) for (int c = 0; c < 8; ++c) { const int d = s - a - c; if (a != c && d >= 0 && d < 8 && n < kTriN) t.v[n++] = uint16_t(a | (c << 4) | (d << 8)); }
    return t;
}
__device__ __constant__ constexpr Tri kTri = make_tri();

template<int NC> struct QpShared {
    static constexpr int RP = (4096 + NC - 1) / NC;
    union { uint16_t ids[4096][8]; uint32_t claim[4096]; };
    uint8_t  nd[4096][8];
    uint32_t dl[RP][kLMax];
    uint16_t price[4096];
    uint16_t qv[1024][4];
    uint8_t  used[4096];
    uint8_t  sub[kSub][kSub];
    uint32_t win[128];
    uint16_t cnt[(RP + 7) & ~7];
    uint16_t al[kSub];
    uint16_t ml[(RP + 31) & ~31];
    int nl;
};
constexpr size_t kQpGroup = 128u << 10, kQpBar = 5 * kQpGroup, kRingBar = kQpBar + 5 * 512, kQpScratch = kRingBar + 5 * 512;   // barrier words: 5 groups of quadpack, 5 layers of ring (W1..W4 + P0)

__device__ __forceinline__ uint4 ld_gpu4(const void* p) { uint4 v; asm volatile("ld.relaxed.gpu.global.v4.u32 {%0,%1,%2,%3}, [%4];" : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "l"(p) : "memory"); return v; }
__device__ __forceinline__ uint2 ld_gpu2(const void* p) { uint2 v; asm volatile("ld.relaxed.gpu.global.v2.u32 {%0,%1}, [%2];" : "=r"(v.x), "=r"(v.y) : "l"(p) : "memory"); return v; }
__device__ __forceinline__ void st_gpu4(void* p, uint4 v) { asm volatile("st.relaxed.gpu.global.v4.u32 [%0], {%1,%2,%3,%4};" :: "l"(p), "r"(v.x), "r"(v.y), "r"(v.z), "r"(v.w) : "memory"); }
__device__ __forceinline__ void st_gpu2(void* p, uint2 v) { asm volatile("st.relaxed.gpu.global.v2.u32 [%0], {%1,%2};" :: "l"(p), "r"(v.x), "r"(v.y) : "memory"); }

// All blocks of a group meet: each writes its own word and waits for the others'. The words only rise, so a block may already be one turn ahead.
__device__ __forceinline__ void meet(uint32_t* bar, int c, int nc, uint32_t& turn) {
    __syncthreads();
    ++turn;
    if (threadIdx.x < 32) {
        const int lane = threadIdx.x; uint32_t v = turn;
        if (lane == 0) asm volatile("st.release.gpu.global.u32 [%0], %1;" :: "l"(bar + c), "r"(turn) : "memory");
        do { if (lane < nc) { asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(bar + lane) : "memory"); } } while (!__all_sync(~0u, v >= turn));
    }
    __syncthreads();
}

// Threshold below which a row meets `want` of `n` live rows on average: distances are Binomial(32768, 1/2), stored as (v - 15744) / 4.
__device__ __forceinline__ uint32_t qp_threshold(int n, float want) {
    const float p = want / float(n);
    if (p > 0.4f) return 255u;
    const float t = sqrtf(-2.0f * logf(p));
    const float z = t - (2.515517f + t * (0.802853f + t * 0.010328f)) / (1.0f + t * (1.432788f + t * (0.189269f + t * 0.001308f)));
    return uint32_t(160.5f - 22.627f * z);
}

// Ring slot with optional 4-step odd-chain lag for 94.2% causal K32 coverage on layers 0..2.
__host__ __device__ constexpr int fp_slot(int ring, int pos, int g, bool joint) {
    const int lag = (joint && g < 3) ? 4 * (ring & 1) : 0;
    return (ring >> 1) * 64 + ((pos + 32 - lag) & 31) * 2 + (ring & 1);
}
// Exact W1 K-axis bijection scatter for P0 rings: (a,b) and (d,c) are K16; (a,d), (b,c), and (d_t,a_{t+1}), (c_t,b_{t+1}) are K32.
__host__ __device__ __forceinline__ void fp_p0_store(uint16_t* p, int ring, int pos, uint16_t a, uint16_t b, uint16_t c, uint16_t d) {
    const unsigned lane16 = unsigned(ring >> 1);
    const unsigned t = unsigned((ring & 1) * 32 + pos);
    const unsigned panel = t >> 1, half = t & 1u;
    const unsigned base = (panel << 7) | ((lane16 >> 1) << 3) | (lane16 & 1u) | (half << 6);
    p[base + 0u] = a; p[base + 2u] = b; p[base + 4u] = d; p[base + 6u] = c;
}

template<int NC, int MAXR, bool ONE = false, int DIAG_W = 14, bool P0_RING = true> // DIAG_W: K16 diagonal col_dist weight in quadpack; P0_RING: closed 4-cycles for P0
__global__ void __launch_bounds__(512, 1)
quadpack_kernel(const uint8_t* __restrict__ dist4, const uint8_t* __restrict__ dist_p0, uint8_t* __restrict__ gs,
                uint16_t* __restrict__ q_verts4, uint16_t* __restrict__ q_verts_p0, uint16_t* __restrict__ q_pi, uint8_t* __restrict__ q_used,
                uint16_t* __restrict__ ch_first, uint16_t* __restrict__ pot, uint16_t* __restrict__ perm, long long* prof,
                const uint8_t* __restrict__ col_dist4 = nullptr, uint16_t* __restrict__ ch_first_p0 = nullptr, uint16_t* __restrict__ perm_w0 = nullptr) {
    static_assert(1 <= NC && NC <= 32, "meet() polls one warp of NC <= 32 group blocks");
    extern __shared__ __align__(16) uint8_t smraw[];
    using SM = QpShared<NC>;
    SM& S = *reinterpret_cast<SM*>(smraw);
    constexpr int RP = SM::RP;                            // rows of a block
    const int c = blockIdx.x, g = blockIdx.y, tid = threadIdx.x, lane = tid & 31, warp = tid >> 5;
    const bool is_p0 = (g == 4);
    const bool open = is_p0 && !P0_RING;                 // P0 open 4-paths when !P0_RING, closed 4-cycles when P0_RING
    const bool joint = (col_dist4 != nullptr) && (g < 3);
    const int r0 = c * RP, nr = min(RP, 4096 - r0);
    const uint8_t* dg = is_p0 ? dist_p0 : dist4 + size_t(g) * 4096u * 4096u;
    const uint8_t* cdg = joint ? (col_dist4 + size_t(g) * 4096u * 4096u) : nullptr;
    uint8_t* gb = gs + size_t(g) * kQpGroup;
    uint8_t *gids = gb, *gnd = gb + 65536, *gprop = gb + 98304;
    uint32_t* bar = reinterpret_cast<uint32_t*>(gs + kQpBar + size_t(g) * 512u);
    uint32_t turn = 0;
    int np = 0;
    auto stamp = [&]() { if (prof && tid == 0 && c == 0 && np < 120) prof[g * 128 + np] = clock64(); ++np; };
    auto group_barrier = [&]() { meet(bar, c, NC, turn); };
    // For flags f[m] of rows tid + 512 m: the rank of every set flag in row order, and the total.
    auto ranks = [&](const bool (&f)[8], int (&idx)[8]) -> int {
        uint32_t mk[8];
        #pragma unroll
        for (int m = 0; m < 8; ++m) { mk[m] = __ballot_sync(~0u, f[m]); if (lane == 0) S.win[16 * m + warp] = mk[m]; }
        __syncthreads();
        uint32_t pc[4];
        #pragma unroll
        for (int i = 0; i < 4; ++i) pc[i] = __popc(S.win[32 * i + lane]);
        #pragma unroll
        for (int m = 0; m < 8; ++m) {
            const int w = 16 * m + warp; uint32_t s = 0;
            #pragma unroll
            for (int i = 0; i < 4; ++i) if (32 * i + lane < w) s += pc[i];
            idx[m] = int(__reduce_add_sync(~0u, s) + __popc(mk[m] & ((1u << lane) - 1u)));
        }
        return int(__reduce_add_sync(~0u, pc[0] + pc[1] + pc[2] + pc[3]));
    };
    #pragma unroll 1
    for (int m = 0; m < 1; ++m) if (tid < 256) reinterpret_cast<uint4*>(S.used)[tid] = make_uint4(0, 0, 0, 0);
    __syncthreads();
    stamp();

    int nl = 0;                                          // live rows of this block; warp w takes S.ml[w], S.ml[w + 16], ...
    auto own = [&]() {
        constexpr int OW = (RP + 31) / 32;
        bool f = false; uint32_t mk = 0;
        if (warp < OW) { f = tid < nr && !S.used[r0 + (tid < nr ? tid : 0)]; mk = __ballot_sync(~0u, f); if (lane == 0) S.win[warp] = mk; }
        __syncthreads();
        if (warp < OW) {
            int before = 0, all = 0;
            #pragma unroll
            for (int w = 0; w < OW; ++w) { const int n = __popc(S.win[w]); if (w < warp) before += n; all += n; }
            if (f) S.ml[before + __popc(mk & ((1u << lane) - 1u))] = uint16_t(tid);
            if (tid == 0) S.nl = all;
        }
        __syncthreads();
        nl = S.nl;
    };

    // Every own live row collects its live neighbours below the threshold, unsorted. Bit 8 i + n + 4 o of a mask stands for byte i of
    // word n of the lane's 16 bytes in half o of a kilobyte.
    auto scan = [&](uint32_t T) {
        const uint32_t K = (128u - (T & 127u)) * 0x01010101u, H = (T & 128u) ? ~0u : 0u;
        auto lt = [&](uint32_t w) { const uint32_t x = (w & 0x7f7f7f7fu) + K; return ((~w & ~x) | (H & ~(w & x))) & 0x80808080u; };   // bit 7 of every byte below T
        uint32_t um[4];
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const uint4 a = reinterpret_cast<const uint4*>(S.used)[lane + 64 * j], b = reinterpret_cast<const uint4*>(S.used)[lane + 64 * j + 32];
            um[j] = a.x | (a.y << 1) | (a.z << 2) | (a.w << 3) | (b.x << 4) | (b.y << 5) | (b.z << 6) | (b.w << 7);
        }
        #pragma unroll 1
        for (int i = warp; i < nl; i += 16) {
            const int ri = S.ml[i], row = r0 + ri;
            const uint4* src = reinterpret_cast<const uint4*>(dg + size_t(row) * 4096u) + lane;
            uint4 v[8]; uint32_t hm[4]; int n = 0;
            #pragma unroll
            for (int m = 0; m < 8; ++m) v[m] = __ldg(src + 32 * m);
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint4 a = v[2 * j], b = v[2 * j + 1];
                uint32_t h = (lt(a.x) >> 7) | (lt(a.y) >> 6) | (lt(a.z) >> 5) | (lt(a.w) >> 4) | (lt(b.x) >> 3) | (lt(b.y) >> 2) | (lt(b.z) >> 1) | lt(b.w);
                h &= ~um[j];
                if (((row >> 4) & 31) == lane && (row >> 10) == j) h &= ~(1u << (8 * (row & 3) + ((row >> 2) & 3) + ((row >> 7) & 4)));
                hm[j] = h; n += __popc(h);
            }
            int pos = n;
            #pragma unroll
            for (int h = 1; h < 32; h <<= 1) { const int u = __shfl_up_sync(~0u, pos, h); if (lane >= h) pos += u; }
            if (lane == 31) S.cnt[ri] = uint16_t(min(pos, kLMax));
            pos -= n;
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                uint32_t h = hm[j]; const uint4 a = v[2 * j], b = v[2 * j + 1];
                while (h && pos < kLMax) {
                    const int p = __ffs(int(h)) - 1; h &= h - 1;
                    const uint32_t x = (p & 4) ? b.x : a.x, y = (p & 4) ? b.y : a.y, z = (p & 4) ? b.z : a.z, u = (p & 4) ? b.w : a.w;
                    const uint32_t w = (p & 2) ? ((p & 1) ? u : z) : ((p & 1) ? y : x);
                    S.dl[ri][pos++] = (((w >> (p & 24)) & 255u) << 12) | uint32_t(16 * lane + 1024 * j + ((p & 4) << 7) + 4 * (p & 3) + (p >> 3));
                }
            }
        }
        __syncthreads();
    };
    // The eight nearest live neighbours of every own live row, nearest first, to global memory.
    auto select = [&]() {
        #pragma unroll 1
        for (int i = warp; i < nl; i += 16) {
            const int ri = S.ml[i], row = r0 + ri, n = S.cnt[ri];
            uint32_t k[3];
            #pragma unroll
            for (int m = 0; m < 3; ++m) { const uint32_t e = lane + 32 * m < n ? S.dl[ri][lane + 32 * m] : ~0u; k[m] = (e != ~0u && !S.used[e & 4095u]) ? e : ~0u; }
            uint32_t o[8];
            #pragma unroll
            for (int s = 0; s < 8; ++s) {
                const uint32_t w = __reduce_min_sync(~0u, min(k[0], min(k[1], k[2])));
                o[s] = w;
                #pragma unroll
                for (int m = 0; m < 3; ++m) if (k[m] == w) k[m] = ~0u;
            }
            if (lane == 0) {
                auto id2 = [&](int s) { return (o[s] & 4095u) | ((o[s + 1] & 4095u) << 16); };
                auto d4 = [&](int s) { return min(o[s] >> 12, 255u) | (min(o[s + 1] >> 12, 255u) << 8) | (min(o[s + 2] >> 12, 255u) << 16) | (min(o[s + 3] >> 12, 255u) << 24); };
                st_gpu4(gids + 16 * row, make_uint4(id2(0), id2(2), id2(4), id2(6)));
                st_gpu2(gnd + 8 * row, make_uint2(d4(0), d4(4)));
            }
        }
    };
    auto fetch = [&]() {
        uint4 a[8]; uint2 b[8]; bool u[8];
        #pragma unroll
        for (int m = 0; m < 8; ++m) {
            const int r = tid + 512 * m; u[m] = S.used[r]; a[m] = make_uint4(0, 0, 0, 0); b[m] = make_uint2(0, 0);
            if (!u[m]) { a[m] = ld_gpu4(gids + 16 * r); b[m] = ld_gpu2(gnd + 8 * r); }
        }
        #pragma unroll
        for (int m = 0; m < 8; ++m) {
            const int r = tid + 512 * m;
            if (u[m]) continue;
            *reinterpret_cast<uint4*>(S.ids[r]) = a[m]; *reinterpret_cast<uint2*>(S.nd[r]) = b[m];
            const uint32_t d0 = b[m].x & 255u, d1 = (b[m].x >> 8) & 255u, d2 = (b[m].x >> 16) & 255u;
            S.price[r] = uint16_t(d0 == 255u ? 480u : d1 == 255u ? 3u * d0 : d2 == 255u ? d0 + 2u * d1 : d0 + d1 + d2);
        }
        __syncthreads();
    };
    auto propose = [&]() {
        #pragma unroll 1
        for (int i = warp; i < nl; i += 16) {
            const int b = r0 + S.ml[i];
            const int pb = S.price[b];
            uint32_t best = ~0u; int a = 0, cc = 0, d = 0;
            if (!open) {
                if constexpr (ONE) {
                int bs = 1 << 30, mx = 0, bj = 0, wa = 0, wd = 0;    // the best of the lane's three without its closing side, then that side
                #pragma unroll
                for (int j = 0; j < kTriRows; ++j) {
                    const uint32_t t = kTri.v[lane + 32 * j]; const int ai = t & 7, ci = (t >> 4) & 7, di = (t >> 8) & 7;
                    const int va = S.ids[b][ai], vc = S.ids[b][ci], ab = S.nd[b][ai], bc = S.nd[b][ci];
                    const int vd = S.ids[vc][di], cd = S.nd[vc][di];
                    const int x = 51 * (ab + bc + cd) - 16 * (int(S.price[va]) + pb + int(S.price[vc]) + int(S.price[vd]));
                    if (ab != 255 && bc != 255 && cd != 255 && vd != b && vd != va && x < bs) { bs = x; mx = max(ab, max(bc, cd)); bj = j; wa = va; wd = vd; }
                }
                if (bs != 1 << 30) { const int da = int(__ldg(dg + size_t(wa) * 4096u + wd)); best = (uint32_t(bs + 51 * da - 12 * max(mx, da) + 65536) << 8) | uint32_t(lane + 32 * bj); }
                } else {
                int base[kTriRows], mx[kTriRows], dda[kTriRows]; bool ok[kTriRows];
                #pragma unroll
                for (int j = 0; j < kTriRows; ++j) {
                    const uint32_t t = kTri.v[lane + 32 * j]; const int ai = t & 7, ci = (t >> 4) & 7, di = (t >> 8) & 7;
                    const int va = S.ids[b][ai], vc = S.ids[b][ci], ab = S.nd[b][ai], bc = S.nd[b][ci];
                    const int vd = S.ids[vc][di], cd = S.nd[vc][di];
                    ok[j] = ab != 255 && bc != 255 && cd != 255 && vd != b && vd != va;
                    int sc = 51 * (ab + bc + cd) - 16 * (int(S.price[va]) + pb + int(S.price[vc]) + int(S.price[vd]));
                    if constexpr (DIAG_W > 0) {
                        if (ok[j] && cdg != nullptr) {
                            const int dk = int(__ldg(cdg + size_t(va) * 4096u + vc)) + int(__ldg(cdg + size_t(b) * 4096u + vd));
                            sc += DIAG_W * (dk - 320);
                        } else if constexpr (P0_RING) {
                            if (ok[j] && is_p0) {
                                const int d1 = int(__ldg(dg + size_t(va) * 4096u + vc));
                                const int d2 = int(__ldg(dg + size_t(b) * 4096u + vd));
                                sc += 16 * (min(d1, d2) - 160);
                            }
                        }
                    }
                    base[j] = sc;
                    mx[j] = max(ab, max(bc, cd));
                    dda[j] = ok[j] ? int(__ldg(dg + size_t(va) * 4096u + vd)) : 0;
                }
                #pragma unroll
                for (int j = 0; j < kTriRows; ++j) if (ok[j]) best = min(best, (uint32_t(base[j] + 51 * dda[j] - 12 * max(mx[j], dda[j]) + 65536) << 8) | uint32_t(lane + 32 * j));
                }
                best = __reduce_min_sync(~0u, best);
                if (best != ~0u) {                       // no triple at all: nothing to look up
                    const uint32_t t = kTri.v[best & 255u];
                    a = S.ids[b][t & 7]; cc = S.ids[b][(t >> 4) & 7]; d = S.ids[cc][(t >> 8) & 7];
                }
            } else {                                     // path a - b - c - d: the three cheapest a, then every (c, d)
                uint32_t k = lane < 8 && S.nd[b][lane] != 255 ? (uint32_t(4 * int(S.nd[b][lane & 7]) - int(S.price[S.ids[b][lane & 7]]) + 65536) << 3) | uint32_t(lane) : ~0u;
                uint32_t ak[3];
                #pragma unroll
                for (int s = 0; s < 3; ++s) { ak[s] = __reduce_min_sync(~0u, k); if (k == ak[s]) k = ~0u; }
                #pragma unroll
                for (int j = 0; j < 2; ++j) {
                    const int e = lane + 32 * j, ci = e >> 3, di = e & 7;
                    const int vc = S.ids[b][ci], bc = S.nd[b][ci], vd = S.ids[vc][di], cd = bc != 255 ? S.nd[vc][di] : 255;
                    if (bc == 255 || cd == 255 || vd == b) continue;
                    uint32_t pick = ~0u;                 // the cheapest a that is neither c nor d
                    #pragma unroll
                    for (int s = 2; s >= 0; --s) if (ak[s] != ~0u && S.ids[b][ak[s] & 7] != vc && S.ids[b][ak[s] & 7] != vd) pick = ak[s];
                    if (pick == ~0u) continue;
                    const int sc = int(pick >> 3) - 65536 + 4 * (bc + cd) - pb - int(S.price[vc]) - int(S.price[vd]);
                    best = min(best, (uint32_t(sc + 65536) << 9) | ((pick & 7u) << 6) | uint32_t(e));
                }
                best = __reduce_min_sync(~0u, best);
                if (best != ~0u) { a = S.ids[b][(best >> 6) & 7]; cc = S.ids[b][(best >> 3) & 7]; d = S.ids[cc][best & 7]; }
            }
            if (lane == 0) {
                const uint64_t p = best == ~0u ? ~0ull : (uint64_t(best >> (open ? 9 : 8)) << 36) | (uint64_t(a) << 24) | (uint64_t(cc) << 12) | uint64_t(d);
                st_gpu2(gprop + 8 * b, make_uint2(uint32_t(p), uint32_t(p >> 32)));
            }
        }
    };
    // All blocks settle the same proposals in the same way, so flags, quads and counts stay equal in the group.
    int nq = 0;
    auto resolve = [&]() -> int {
        uint2 p[8]; bool w[8]; int idx[8];
        #pragma unroll
        for (int m = 0; m < 8; ++m) { const int r = tid + 512 * m; p[m] = make_uint2(~0u, ~0u); if (!S.used[r]) p[m] = ld_gpu2(gprop + 8 * r); }
        #pragma unroll
        for (int m = 0; m < 8; ++m) w[m] = false;
        const int lv = 4096 - 4 * nq, npass = lv > 1300 ? 1 : lv > 700 ? 2 : 4;
        #pragma unroll 1
        for (int ps = 0; ps < npass; ++ps) {                 // late rounds: a proposal that lost only against another loser gets one more chance
            #pragma unroll
            for (int m = 0; m < 2; ++m) reinterpret_cast<uint4*>(S.claim)[tid + 512 * m] = make_uint4(~0u, ~0u, ~0u, ~0u);
            __syncthreads();
            bool on[8]; uint32_t kb[8], ra[8], rc[8], rd[8];
            #pragma unroll
            for (int m = 0; m < 8; ++m) {
                const uint32_t b = tid + 512 * m; kb[m] = ((p[m].y >> 4) << 12) | b; ra[m] = (p[m].x >> 24) | ((p[m].y & 15u) << 8); rc[m] = (p[m].x >> 12) & 4095u; rd[m] = p[m].x & 4095u;
                on[m] = p[m].y != ~0u && !w[m] && (ps == 0 || !(S.used[b] | S.used[ra[m]] | S.used[rc[m]] | S.used[rd[m]]));
                if (on[m]) { atomicMin(&S.claim[b], kb[m]); atomicMin(&S.claim[ra[m]], kb[m]); atomicMin(&S.claim[rc[m]], kb[m]); atomicMin(&S.claim[rd[m]], kb[m]); }
            }
            __syncthreads();
            #pragma unroll
            for (int m = 0; m < 8; ++m) if (on[m]) {
                const uint32_t b = tid + 512 * m;
                if (S.claim[b] == kb[m] && S.claim[ra[m]] == kb[m] && S.claim[rc[m]] == kb[m] && S.claim[rd[m]] == kb[m]) { w[m] = true; S.used[b] = 1; S.used[ra[m]] = 1; S.used[rc[m]] = 1; S.used[rd[m]] = 1; }
            }
            __syncthreads();
        }
        const int total = ranks(w, idx);
        #pragma unroll
        for (int m = 0; m < 8; ++m) if (w[m])
            *reinterpret_cast<uint2*>(S.qv[nq + idx[m]]) = make_uint2(((p[m].x >> 24) | ((p[m].y & 15u) << 8)) | (uint32_t(tid + 512 * m) << 16), ((p[m].x >> 12) & 4095u) | ((p[m].x & 4095u) << 16));
        nq += total;
        __syncthreads();
        return total;
    };

    int seen = 4096, last = 1;                           // live rows at the last scan, quads of the last round
    own();
    scan(qp_threshold(4096, 64.0f));
    stamp();
    #pragma unroll 1
    for (int rd = 0; rd < MAXR; ++rd) {
        const int live = 4096 - 4 * nq;
        if (live <= kSub) break;
        if (rd) own();
        if (last == 0 || 10 * live < 3 * seen) { scan(last == 0 ? 255u : qp_threshold(live, 56.0f)); seen = live; }
        stamp();
        select(); group_barrier(); stamp();
        fetch(); stamp();
        propose(); stamp(); group_barrier(); stamp();
        last = resolve(); stamp();
        if (prof && tid == 0 && c == 0 && rd < 40) prof[5 * 128 + g * 40 + rd] = last;
    }
    // At most 64 live rows are left. Greedy on their own small matrix; above that (never with random weights) fill in row order.
    {
        bool f[8]; int idx[8];
        #pragma unroll
        for (int m = 0; m < 8; ++m) f[m] = !S.used[tid + 512 * m];
        const int n = ranks(f, idx);
        if (n > kSub) {
            #pragma unroll
            for (int m = 0; m < 8; ++m) if (f[m]) S.qv[nq + (idx[m] >> 2)][idx[m] & 3] = uint16_t(tid + 512 * m);
            __syncthreads();
        } else if (n > 0) {
            #pragma unroll
            for (int m = 0; m < 8; ++m) if (f[m]) S.al[idx[m]] = uint16_t(tid + 512 * m);
            __syncthreads();
            #pragma unroll
            for (int m = 0; m < 8; ++m) { const int e = tid + 512 * m, x = e >> 6, y = e & 63; if (x < n && y < n) S.sub[x][y] = __ldg(dg + size_t(S.al[x]) * 4096u + S.al[y]); }
            __syncthreads();
            if (warp == 0) {
                uint64_t av = n == 64 ? ~0ull : (1ull << n) - 1ull;
                auto pick = [&](int x, int y, int wx, int wy) {
                    uint32_t k = ~0u;
                    #pragma unroll
                    for (int m = 0; m < 2; ++m) { const int e = lane + 32 * m; if ((av >> e) & 1ull) k = min(k, (uint32_t(wx * int(S.sub[x][e]) + wy * int(S.sub[y][e])) << 6) | uint32_t(e)); }
                    const int r = int(__reduce_min_sync(~0u, k) & 63u); av &= ~(1ull << r); return r;
                };
                #pragma unroll 1
                for (int q = nq; q < 1024; ++q) {
                    const int a = (uint32_t(av) ? __ffs(int(uint32_t(av))) : 32 + __ffs(int(uint32_t(av >> 32)))) - 1; av &= ~(1ull << a);
                    const int b = pick(a, a, 1, 0), cc = pick(b, b, 1, 0), d = open ? pick(cc, cc, 1, 0) : pick(cc, a, 34, 24);
                    if (lane == 0) { S.qv[q][0] = S.al[a]; S.qv[q][1] = S.al[b]; S.qv[q][2] = S.al[cc]; S.qv[q][3] = S.al[d]; }
                }
            }
            __syncthreads();
        }
    }
    stamp();
    // The orders and prices of the quads, as phase 3b of par32 writes them for the chains.
    constexpr int QP = (1024 + NC - 1) / NC;
    if (tid < QP) {
        const int q = c * QP + tid;
        if (q < 1024) {
            const uint2 qw = *reinterpret_cast<const uint2*>(S.qv[q]);
            if (is_p0) {
                *reinterpret_cast<uint2*>(q_verts_p0 + 4 * q) = qw;
                if constexpr (P0_RING) {
                    if (q < 32) {
                        *reinterpret_cast<uint2*>(ch_first_p0 + 4 * q) = qw;
                        fp_p0_store(perm_w0, q, 0, uint16_t(qw.x), uint16_t(qw.x >> 16), uint16_t(qw.y), uint16_t(qw.y >> 16));
                    }
                }
            } else {
                const int gq = g * 1024 + q;
                *reinterpret_cast<uint2*>(q_verts4 + 4 * gq) = qw;
                const uint32_t a[4] = {qw.x & 0xffffu, qw.x >> 16, qw.y & 0xffffu, qw.y >> 16};
                const uint32_t e0 = __ldg(dg + size_t(a[0]) * 4096u + a[1]), e1 = __ldg(dg + size_t(a[1]) * 4096u + a[2]);
                const uint32_t e2 = __ldg(dg + size_t(a[2]) * 4096u + a[3]), e3 = __ldg(dg + size_t(a[3]) * 4096u + a[0]);
                auto cost = [](uint32_t w, uint32_t x, uint32_t y, uint32_t z) { return 35u * w + 31u * x + 34u * y + 24u * z; };
                const uint32_t r[8] = {cost(e0, e1, e2, e3), cost(e1, e2, e3, e0), cost(e2, e3, e0, e1), cost(e3, e0, e1, e2),
                                       cost(e3, e2, e1, e0), cost(e0, e3, e2, e1), cost(e1, e0, e3, e2), cost(e2, e1, e0, e3)};
                uint32_t mv = ~0u, sum = 0;
                #pragma unroll
                for (int i = 0; i < 8; ++i) { mv = min(mv, (r[i] << 3) | uint32_t(i)); sum += r[i]; }
                const uint32_t mn = mv >> 3, ori = mv & 7u, shift = 2048u - ((sum - 8u * mn) >> 4);
                pot[g * 4096 + q] = uint16_t(shift);
                #pragma unroll
                for (int i = 0; i < 8; ++i) q_pi[8 * gq + i] = uint16_t(r[i] - mn + shift);
                q_used[gq] = q < 32 ? 1 : 0;
                if (q < 32) {
                    const int st = (ori & 4) ? 3 : 1, s0 = ori & 3;
                    const int slot0 = fp_slot(q, 0, g, joint);
                    auto at = [&](int i) { return uint16_t(i < 2 ? (qw.x >> (16 * i)) : (qw.y >> (16 * (i - 2)))); };
                    #pragma unroll
                    for (int i = 0; i < 4; ++i) { const uint16_t v = at((s0 + i * st) & 3); ch_first[(g * 32 + q) * 4 + i] = v; perm[g * 4096 + 4 * slot0 + i] = v; }
                }
            }
        }
    }
    stamp();
}
// ------------------------------------------------------------------ 3. rings of 32 quads
// 32 blocks a layer, one ring each; end 0 grows after the first quad, end 1 before it. All 64 ends of a layer bid for the free quads in
// one auction a step, which every block settles in the same way. The last 32 quads close the rings with both links in the price.
struct RingShared {
    union {
        struct { uint32_t tail[2][4096]; uint32_t ktail[2][4096]; }; // distances of every row to end rows + K32 partners
        struct { uint32_t owner[1024]; uint32_t arb[8][65]; uint32_t mat[32][33]; };
    };
    uint64_t qv[1024];
    uint64_t placed_qv[1024];                            // deterministically replicated placed quads (0 races, 0 extra barriers)
    uint4    pi[1024];
    uint8_t  used[1024];
    uint32_t wtop[16][8];
    uint32_t top[2][8];
    uint32_t cnt[8];
    uint16_t rows[2][4];
    uint16_t rq[32];
    int      knb[2];
};
__global__ void __launch_bounds__(512, 1)
ring_kernel(const uint8_t* __restrict__ dist4, uint8_t* __restrict__ gs, const uint16_t* __restrict__ q_verts4, const uint16_t* __restrict__ q_pi,
            const uint16_t* __restrict__ pot, const uint16_t* __restrict__ ch_first, uint16_t* __restrict__ perm, long long* prof,
            const uint8_t* __restrict__ col_dist4 = nullptr) {
    extern __shared__ __align__(16) uint8_t smraw[];
    RingShared& S = *reinterpret_cast<RingShared*>(smraw);
    const int c = blockIdx.x, g = blockIdx.y, tid = threadIdx.x, lane = tid & 31, warp = tid >> 5, end = tid >> 8, t8 = tid & 255;
    const bool joint = (col_dist4 != nullptr) && (g < 3);
    const uint8_t* dg = dist4 + size_t(g) * 4096u * 4096u;
    const uint8_t* cdg = joint ? (col_dist4 + size_t(g) * 4096u * 4096u) : nullptr;
    uint32_t* cands = reinterpret_cast<uint32_t*>(gs + size_t(g) * kQpGroup);              // two turns of 512 words, then the closing matrix
    uint32_t* close = cands + 1024;
    uint32_t* bar = reinterpret_cast<uint32_t*>(gs + kRingBar + size_t(g) * 512u);
    uint32_t turn_no = 0;
    int np = 0;
    auto stamp = [&]() { if (prof && tid == 0 && c == 0 && g == 0 && np < 120) prof[840 + np] = clock64(); ++np; };
    auto group_barrier = [&]() { meet(bar, c, 32, turn_no); };
    auto orient_q = [](uint64_t q, int ori) -> uint64_t {
        const int st = (ori & 4) ? 3 : 1, s0 = ori & 3;
        uint64_t r = 0;
        #pragma unroll
        for (int i = 0; i < 4; ++i) r |= ((q >> (16 * ((s0 + i * st) & 3))) & 0xffffull) << (16 * i);
        return r;
    };
    auto put = [&](int ring, int pos, uint64_t q, int ori, int e, bool keep) {             // quad q, turned by ori, at a place of a ring
        const int st = (ori & 4) ? 3 : 1, s0 = ori & 3, slot = fp_slot(ring, pos, g, joint);
        #pragma unroll
        for (int i = 0; i < 4; ++i) { const uint16_t v = uint16_t(q >> (16 * ((s0 + i * st) & 3))); perm[g * 4096 + 4 * slot + i] = v; if (keep) S.rows[e][i] = v; }
    };
    #pragma unroll
    for (int m = 0; m < 2; ++m) {
        const int q = tid + 512 * m;
        S.qv[q] = reinterpret_cast<const uint64_t*>(q_verts4)[g * 1024 + q];
        S.pi[q] = reinterpret_cast<const uint4*>(q_pi)[g * 1024 + q];
        S.used[q] = q < 32 ? 1 : 0;
        S.placed_qv[q] = ~0ull;
    }
    __syncthreads();
    if (tid < 32) {
        const uint64_t fq = reinterpret_cast<const uint64_t*>(ch_first)[g * 32 + tid];
        S.placed_qv[fp_slot(tid, 0, g, joint)] = fq;
        if (tid == c) {
            #pragma unroll
            for (int i = 0; i < 4; ++i) { const uint16_t v = uint16_t(fq >> (16 * i)); S.rows[0][i] = v; S.rows[1][i] = v; }
        }
    }
    __syncthreads();

    auto avg4 = [](uint32_t a, uint32_t b) -> uint32_t { return (a & b) + (((a ^ b) >> 1) & 0x7f7f7f7fu); };
    auto load_rows = [&](int pos0, int pos1) {
        uint4 v[4];
        #pragma unroll
        for (int i = 0; i < 4; ++i) v[i] = __ldg(reinterpret_cast<const uint4*>(dg + size_t(S.rows[end][i]) * 4096u) + t8);
        uint4 kv[4];
        int n_knb = 0;
        if (joint) {
            const int pos = end == 0 ? pos0 : pos1;
            if (pos >= 0) {
                const int slot = fp_slot(c, pos, g, true);
                const uint64_t q_same = S.placed_qv[slot ^ 1];
                const bool rev = (g == 2);
                const bool intr = (((slot >> 4) ^ slot) & 1) != 0;
                const int delta = (!intr && rev) ? -49 : 15;
                const int other = (slot + ((slot & 1) ? delta : -delta)) & 1023;
                const bool valid_o = intr || ((slot >> 5) & 3) != (((slot & 1) ^ int(rev)) ? 3 : 0);
                const uint64_t q_other = valid_o ? S.placed_qv[other] : ~0ull;
                n_knb = int(q_same != ~0ull) + int(q_other != ~0ull);
                if (n_knb == 1) {
                    const uint64_t qk = (q_same != ~0ull) ? q_same : q_other;
                    const bool qk_is_prev = ((slot & 1) != 0) ? (q_same != ~0ull) : (q_other != ~0ull);
                    #pragma unroll
                    for (int i = 0; i < 4; ++i) {
                        const uint4 qa = __ldg(reinterpret_cast<const uint4*>(cdg + size_t(uint16_t(qk >> (16 * i))) * 4096u) + t8);
                        const bool has_cr = (i < 2) ? qk_is_prev : !qk_is_prev;
                        if (has_cr) {
                            const uint4 cr = __ldg(reinterpret_cast<const uint4*>(cdg + size_t(uint16_t(qk >> (16 * (i ^ 2)))) * 4096u) + t8);
                            kv[i] = make_uint4(avg4(qa.x, avg4(qa.x, cr.x)), avg4(qa.y, avg4(qa.y, cr.y)),
                                               avg4(qa.z, avg4(qa.z, cr.z)), avg4(qa.w, avg4(qa.w, cr.w)));
                        } else {
                            kv[i] = qa;
                        }
                    }
                } else if (n_knb == 2) {
                    const bool slot_odd = (slot & 1) != 0;
                    #pragma unroll
                    for (int i = 0; i < 4; ++i) {
                        const uint4 sa = __ldg(reinterpret_cast<const uint4*>(cdg + size_t(uint16_t(q_same  >> (16 * i))) * 4096u) + t8);
                        const uint4 sb = __ldg(reinterpret_cast<const uint4*>(cdg + size_t(uint16_t(q_other >> (16 * i))) * 4096u) + t8);
                        const uint64_t qcr = ((i < 2) ? slot_odd : !slot_odd) ? q_same : q_other;
                        const uint4 cr = __ldg(reinterpret_cast<const uint4*>(cdg + size_t(uint16_t(qcr >> (16 * (i ^ 2)))) * 4096u) + t8);
                        const uint32_t m0 = avg4(sa.x, sb.x), m1 = avg4(sa.y, sb.y);
                        const uint32_t m2 = avg4(sa.z, sb.z), m3 = avg4(sa.w, sb.w);
                        kv[i] = make_uint4(avg4(m0, avg4(m0, cr.x)), avg4(m1, avg4(m1, cr.y)),
                                           avg4(m2, avg4(m2, cr.z)), avg4(m3, avg4(m3, cr.w)));
                    }
                }
            }
        }
        if (t8 == 0) S.knb[end] = n_knb;
        __syncthreads();                                 // the table shares its place with the last auction
        auto pack = [&](uint32_t* dst_t, int i, uint32_t w0, uint32_t w1, uint32_t w2, uint32_t w3) {
            const uint32_t a = __byte_perm(w0, w1, 0x5140u), b = __byte_perm(w2, w3, 0x5140u), d = __byte_perm(w0, w1, 0x7362u), e = __byte_perm(w2, w3, 0x7362u);
            reinterpret_cast<uint4*>(dst_t)[4 * t8 + i] = make_uint4(__byte_perm(a, b, 0x5410u), __byte_perm(a, b, 0x7632u), __byte_perm(d, e, 0x5410u), __byte_perm(d, e, 0x7632u));
        };
        pack(S.tail[end], 0, v[0].x, v[1].x, v[2].x, v[3].x); pack(S.tail[end], 1, v[0].y, v[1].y, v[2].y, v[3].y);
        pack(S.tail[end], 2, v[0].z, v[1].z, v[2].z, v[3].z); pack(S.tail[end], 3, v[0].w, v[1].w, v[2].w, v[3].w);
        if (n_knb > 0) {
            pack(S.ktail[end], 0, kv[0].x, kv[1].x, kv[2].x, kv[3].x); pack(S.ktail[end], 1, kv[0].y, kv[1].y, kv[2].y, kv[3].y);
            pack(S.ktail[end], 2, kv[0].z, kv[1].z, kv[2].z, kv[3].z); pack(S.ktail[end], 3, kv[0].w, kv[1].w, kv[2].w, kv[3].w);
        }
        __syncthreads();
    };
    // Links of a quad to an end for all eight turns, two turns in each word: 11 for the turned pair, 3 for the straight one, plus K32 col_dist.
    auto links = [&](int e, uint64_t q, uint32_t (&o)[4], int knb) {
        uint32_t ev[4], od[4];
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const uint32_t pk = S.tail[e][uint16_t(q >> (16 * j))], x = pk & 0x00ff00ffu, y = (pk >> 8) & 0x00ff00ffu;
            if (e == 0) { ev[j] = 11u * __byte_perm(pk, 0u, 0x4143u) + 3u * x; od[j] = 11u * x + 3u * y; }
            else        { ev[j] = 11u * __byte_perm(pk, 0u, 0x4341u) + 3u * x; od[j] = 11u * __byte_perm(pk, 0u, 0x4042u) + 3u * y; }
        }
        auto sw = [](uint32_t x) { return __byte_perm(x, 0u, 0x1032u); };
        o[0] = ev[0] + od[1] + sw(ev[2] + od[3]); o[1] = ev[1] + od[2] + sw(ev[3] + od[0]);
        o[2] = ev[0] + od[3] + sw(ev[2] + od[1]); o[3] = ev[1] + od[0] + sw(ev[3] + od[2]);
        if (knb > 0) {
            const uint32_t kw = (knb == 2) ? 28u : 14u;
            uint32_t ke[4], ko[4];
            #pragma unroll
            for (int j = 0; j < 4; ++j) {
                const uint32_t kp = S.ktail[e][uint16_t(q >> (16 * j))];
                ke[j] = kw * (kp & 0x00ff00ffu);
                ko[j] = kw * ((kp >> 8) & 0x00ff00ffu);
            }
            o[0] += ke[0] + ko[1] + sw(ke[2] + ko[3]); o[1] += ke[1] + ko[2] + sw(ke[3] + ko[0]);
            o[2] += ke[0] + ko[3] + sw(ke[2] + ko[1]); o[3] += ke[1] + ko[0] + sw(ke[3] + ko[2]);
        }
    };
    auto best_turn = [&](const uint32_t (&o)[4], const uint4& p) -> uint32_t {
        const uint32_t a = o[0] + __byte_perm(p.x, p.y, 0x5410u), b = o[1] + __byte_perm(p.x, p.y, 0x7632u), d = o[2] + __byte_perm(p.z, p.w, 0x5410u), e = o[3] + __byte_perm(p.z, p.w, 0x7632u);
        return min(min(min(((a & 65535u) << 3) | 0u, ((b & 65535u) << 3) | 1u), min(((a >> 16) << 3) | 2u, ((b >> 16) << 3) | 3u)),
                   min(min(((d & 65535u) << 3) | 4u, ((e & 65535u) << 3) | 5u), min(((d >> 16) << 3) | 6u, ((e >> 16) << 3) | 7u)));
    };

    stamp();
    #pragma unroll 1
    for (int t = 1; t <= 15; ++t) {
        load_rows(t, 32 - t);
        stamp();
        const int my_knb = S.knb[end];
        uint32_t r[4] = {~0u, ~0u, ~0u, ~0u};
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            const int q = t8 + 256 * m;
            if (S.used[q]) continue;
            uint32_t o[4]; links(end, S.qv[q], o, my_knb);
            const uint32_t bv = best_turn(o, S.pi[q]), key = ((bv >> 3) << 13) | (uint32_t(q) << 3) | (bv & 7u);
            r[3] = min(r[3], max(r[2], key)); r[2] = min(r[2], max(r[1], key)); r[1] = min(r[1], max(r[0], key)); r[0] = min(r[0], key);
        }
        #pragma unroll
        for (int k = 0; k < 8; ++k) {
            const uint32_t w = __reduce_min_sync(~0u, r[0]);
            if (lane == 0) S.wtop[warp][k] = w;
            if (r[0] == w) { r[0] = r[1]; r[1] = r[2]; r[2] = r[3]; r[3] = ~0u; }
        }
        __syncthreads();
        uint32_t* turn = cands + (t & 1) * 512;
        stamp();
        if ((warp & 7) == 0) {                           // eight sorted lists to one
            uint32_t cur = S.wtop[8 * end + (lane >> 2)][lane & 3], alt = S.wtop[8 * end + (lane >> 2)][4 + (lane & 3)];
            uint32_t o[8];
            #pragma unroll
            for (int k = 0; k < 8; ++k) { o[k] = __reduce_min_sync(~0u, cur); if (cur == o[k]) { cur = alt; alt = ~0u; } }
            if (lane == 0) { st_gpu4(turn + (32 * end + c) * 8, make_uint4(o[0], o[1], o[2], o[3])); st_gpu4(turn + (32 * end + c) * 8 + 4, make_uint4(o[4], o[5], o[6], o[7])); }
        }
        group_barrier();
        stamp();
        { uint32_t v; asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(turn + tid) : "memory"); S.arb[tid & 7][tid >> 3] = v; }
        #pragma unroll
        for (int m = 0; m < 2; ++m) S.owner[tid + 512 * m] = ~0u;
        __syncthreads();
        if (warp == 0) {
            int wq[2] = {-1, -1}, wo[2] = {0, 0};
            #pragma unroll 1
            for (int k = 0; k < 8; ++k) {
                if (!__any_sync(~0u, wq[0] < 0 || wq[1] < 0)) break;
                uint32_t v[2], key[2]; bool bid[2];
                #pragma unroll
                for (int e = 0; e < 2; ++e) {
                    v[e] = S.arb[k][32 * e + lane]; bid[e] = wq[e] < 0 && v[e] != ~0u; key[e] = (uint32_t(k) << 24) | ((v[e] >> 13) << 6) | uint32_t(32 * e + lane);
                    if (bid[e]) atomicMin(&S.owner[(v[e] >> 3) & 1023u], key[e]);
                }
                __syncwarp();
                #pragma unroll
                for (int e = 0; e < 2; ++e) if (bid[e] && S.owner[(v[e] >> 3) & 1023u] == key[e]) { wq[e] = int((v[e] >> 3) & 1023u); wo[e] = int(v[e] & 7u); }
                __syncwarp();
            }
            #pragma unroll 1
            for (int e = 0; e < 2; ++e) {                // an end without a winner takes any free quad, in order
                uint32_t pend = __ballot_sync(~0u, wq[e] < 0);
                #pragma unroll 1
                for (int b = 0; pend && b < 1024; b += 32) {
                    uint32_t av = __ballot_sync(~0u, S.owner[b + lane] == ~0u && !S.used[b + lane]);
                    while (pend && av) {
                        const int q = b + __ffs(int(av)) - 1;
                        if (lane == __ffs(int(pend)) - 1) { wq[e] = q; S.owner[q] = 0u; }
                        pend &= pend - 1; av &= av - 1;
                    }
                    __syncwarp();
                }
            }
            __syncwarp();
            S.used[wq[0]] = 1; S.used[wq[1]] = 1;
            if (joint) {
                S.placed_qv[fp_slot(lane, t, g, true)]      = orient_q(S.qv[wq[0]], wo[0]);
                S.placed_qv[fp_slot(lane, 32 - t, g, true)] = orient_q(S.qv[wq[1]], wo[1]);
            }
            if (lane == c) { put(c, t, S.qv[wq[0]], wo[0], 0, true); put(c, 32 - t, S.qv[wq[1]], wo[1], 1, true); }
        }
        __syncthreads();
        stamp();
    }
    // The last 32 quads.
    load_rows(16, -1);
    {
        const uint32_t f = tid < 256 ? reinterpret_cast<const uint32_t*>(S.used)[tid] : ~0u;
        uint32_t fr = 0;
        #pragma unroll
        for (int b = 0; b < 4; ++b) if (((f >> (8 * b)) & 255u) == 0u) fr |= 1u << b;
        int pos = __popc(fr);
        #pragma unroll
        for (int h = 1; h < 32; h <<= 1) { const int u = __shfl_up_sync(~0u, pos, h); if (lane >= h) pos += u; }
        if (lane == 31 && warp < 8) S.cnt[warp] = pos;
        __syncthreads();
        pos -= __popc(fr);
        #pragma unroll
        for (int w = 0; w < 7; ++w) if (w < warp) pos += S.cnt[w];
        while (fr) { S.rq[pos++] = uint16_t(4 * tid + __ffs(int(fr)) - 1); fr &= fr - 1; }
        __syncthreads();
    }
    if (tid < 32) {
        const int q = S.rq[tid]; uint32_t a[4], b[4]; links(0, S.qv[q], a, S.knb[0]); links(1, S.qv[q], b, 0);
        #pragma unroll
        for (int i = 0; i < 4; ++i) a[i] += b[i];
        const uint32_t v = best_turn(a, S.pi[q]) - (uint32_t(pot[g * 4096 + q]) << 3);
        asm volatile("st.relaxed.gpu.global.u32 [%0], %1;" :: "l"(close + 32 * c + tid), "r"(v) : "memory");
    }
    group_barrier();
    if (c == 0) {
        #pragma unroll
        for (int m = 0; m < 2; ++m) { const int i = tid + 512 * m; uint32_t v; asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(close + i) : "memory"); S.mat[i >> 5][i & 31] = v; }
        __syncthreads();
        // Cheapest pair first. Warp w holds rings w and w + 16 in registers, lane = quad.
        const uint32_t v0 = S.mat[warp][lane], v1 = S.mat[warp + 16][lane];
        uint32_t ui = 0, uj = 0;
        #pragma unroll 1
        for (int it = 0; it < 32; ++it) {
            uint32_t k = ~0u;
            if (!((uj >> lane) & 1u)) {
                if (!((ui >> warp) & 1u)) k = ((v0 >> 3) << 10) | uint32_t(warp << 5) | uint32_t(lane);
                if (!((ui >> (warp + 16)) & 1u)) k = min(k, ((v1 >> 3) << 10) | uint32_t((warp + 16) << 5) | uint32_t(lane));
            }
            k = __reduce_min_sync(~0u, k);
            if (lane == 0) S.wtop[warp][it & 1] = k;
            __syncthreads();
            k = __reduce_min_sync(~0u, S.wtop[lane & 15][it & 1]);
            const int ring = (k >> 5) & 31, quad = k & 31;
            ui |= 1u << ring; uj |= 1u << quad;
            if (tid == ring) put(ring, 16, S.qv[S.rq[quad]], int(S.mat[ring][quad] & 7u), 0, false);
        }
    }
    stamp();
}

// ------------------------------------------------------------------ 4. P0 (W1 columns) 32 rings of 32 closed 4-cycles
// 32 blocks on D_col(W1), linking both K32 rails (d_prev -> a_cur) + (c_prev -> b_cur) across all 8 D_4 orientations.
struct P0RingShared {
    union {
        uint32_t tail[2][4096];
        struct { uint32_t owner[1024]; uint32_t arb[8][65]; uint32_t mat[32][33]; };
    };
    uint64_t qv[1024];
    uint32_t qdiag[1024];
    uint8_t  used[1024];
    uint32_t wtop[16][8];
    uint32_t cnt[8];
    uint16_t rows[2][4];
    uint16_t rq[32];
};
__global__ void __launch_bounds__(512, 1)
ring_p0_kernel(const uint8_t* __restrict__ dist_p0, uint8_t* __restrict__ gs, const uint16_t* __restrict__ q_verts_p0,
               const uint16_t* __restrict__ ch_first_p0, uint16_t* __restrict__ perm_w0) {
    extern __shared__ __align__(16) uint8_t smraw[];
    P0RingShared& S = *reinterpret_cast<P0RingShared*>(smraw);
    const int c = blockIdx.x, tid = threadIdx.x, lane = tid & 31, warp = tid >> 5, end = tid >> 8, t8 = tid & 255;
    uint32_t* cands = reinterpret_cast<uint32_t*>(gs + size_t(4) * kQpGroup);
    uint32_t* close = cands + 1024;
    uint32_t* bar = reinterpret_cast<uint32_t*>(gs + kRingBar + size_t(4) * 512u);
    uint32_t turn_no = 0;
    auto group_barrier = [&]() { meet(bar, c, 32, turn_no); };
    auto put = [&](int ring, int pos, uint64_t q, int ori, int e, bool keep) {
        const int st = (ori & 4) ? 3 : 1, s0 = ori & 3;
        uint16_t v[4];
        #pragma unroll
        for (int i = 0; i < 4; ++i) { v[i] = uint16_t(q >> (16 * ((s0 + i * st) & 3))); if (keep) S.rows[e][i] = v[i]; }
        fp_p0_store(perm_w0, ring, pos, v[0], v[1], v[2], v[3]);
    };
    #pragma unroll
    for (int m = 0; m < 2; ++m) {
        const int q = tid + 512 * m;
        const uint64_t qw = reinterpret_cast<const uint64_t*>(q_verts_p0)[q];
        S.qv[q] = qw;
        const uint16_t v0 = uint16_t(qw), v1 = uint16_t(qw >> 16), v2 = uint16_t(qw >> 32), v3 = uint16_t(qw >> 48);
        const uint32_t d_bd = 24u * uint32_t(__ldg(dist_p0 + size_t(v1) * 4096u + v3));
        const uint32_t d_ac = 24u * uint32_t(__ldg(dist_p0 + size_t(v0) * 4096u + v2));
        S.qdiag[q] = d_bd | (d_ac << 16);
        S.used[q] = q < 32 ? 1 : 0;
    }
    if (tid < 4) { const uint16_t v = ch_first_p0[c * 4 + tid]; S.rows[0][tid] = v; S.rows[1][tid] = v; }
    __syncthreads();

    auto load_rows = [&]() {
        uint4 v[4];
        #pragma unroll
        for (int i = 0; i < 4; ++i) v[i] = __ldg(reinterpret_cast<const uint4*>(dist_p0 + size_t(S.rows[end][i]) * 4096u) + t8);
        __syncthreads();
        auto pack = [&](int i, uint32_t w0, uint32_t w1, uint32_t w2, uint32_t w3) {
            const uint32_t a = __byte_perm(w0, w1, 0x5140u), b = __byte_perm(w2, w3, 0x5140u), d = __byte_perm(w0, w1, 0x7362u), e = __byte_perm(w2, w3, 0x7362u);
            reinterpret_cast<uint4*>(S.tail[end])[4 * t8 + i] = make_uint4(__byte_perm(a, b, 0x5410u), __byte_perm(a, b, 0x7632u), __byte_perm(d, e, 0x5410u), __byte_perm(d, e, 0x7632u));
        };
        pack(0, v[0].x, v[1].x, v[2].x, v[3].x); pack(1, v[0].y, v[1].y, v[2].y, v[3].y);
        pack(2, v[0].z, v[1].z, v[2].z, v[3].z); pack(3, v[0].w, v[1].w, v[2].w, v[3].w);
        __syncthreads();
    };
    // Both K32 rails (32) + inter-quad K16_CROSS (24) for all 8 D_4 turns, two turns packed per u32 (max 51,000 <= 65,535 at close).
    // e == 0: 32*(D[prev[3],cur[0]] + D[prev[2],cur[1]]) + 24*D[prev[2],cur[0]];
    // e == 1: 32*(D[next[0],cur[3]] + D[next[1],cur[2]]) + 24*D[next[0],cur[2]].
    auto links = [&](int e, uint64_t q, uint32_t (&o)[4]) {
        uint32_t p0[4], p1[4];
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            const uint32_t pk = S.tail[e][uint16_t(q >> (16 * j))];
            if (e == 0) {
                const uint32_t d2 = (pk >> 16) & 255u;
                p0[j] = (((pk >> 24) & 255u) << 5) + d2 * 24u;
                p1[j] = d2 << 5;
            } else {
                const uint32_t d0 = pk & 255u;
                p0[j] = d0 << 5;
                p1[j] = (((pk >> 8) & 255u) << 5) + d0 * 24u;
            }
        }
        if (e == 0) {
            o[0] = (p0[0] + p1[1]) | ((p0[2] + p1[3]) << 16);
            o[1] = (p0[1] + p1[2]) | ((p0[3] + p1[0]) << 16);
            o[2] = (p0[0] + p1[3]) | ((p0[2] + p1[1]) << 16);
            o[3] = (p0[1] + p1[0]) | ((p0[3] + p1[2]) << 16);
        } else {
            o[0] = (p0[3] + p1[2]) | ((p0[1] + p1[0]) << 16);
            o[1] = (p0[0] + p1[3]) | ((p0[2] + p1[1]) << 16);
            o[2] = (p0[1] + p1[2]) | ((p0[3] + p1[0]) << 16);
            o[3] = (p0[2] + p1[3]) | ((p0[0] + p1[1]) << 16);
        }
    };
    auto best_turn = [&](const uint32_t (&o)[4], uint32_t qd) -> uint32_t {
        const uint32_t ev = (qd & 65535u) * 0x00010001u, od = (qd >> 16) * 0x00010001u;
        const uint32_t a = o[0] + ev, b = o[1] + od, d = o[2] + ev, e = o[3] + od;
        return min(min(min(((a & 65535u) << 3) | 0u, ((b & 65535u) << 3) | 1u), min(((a >> 16) << 3) | 2u, ((b >> 16) << 3) | 3u)),
                   min(min(((d & 65535u) << 3) | 4u, ((e & 65535u) << 3) | 5u), min(((d >> 16) << 3) | 6u, ((e >> 16) << 3) | 7u)));
    };

    #pragma unroll 1
    for (int t = 1; t <= 15; ++t) {
        load_rows();
        uint32_t r[4] = {~0u, ~0u, ~0u, ~0u};
        #pragma unroll
        for (int m = 0; m < 4; ++m) {
            const int q = t8 + 256 * m;
            if (S.used[q]) continue;
            uint32_t o[4]; links(end, S.qv[q], o);
            const uint32_t bv = best_turn(o, S.qdiag[q]), key = ((bv >> 3) << 13) | (uint32_t(q) << 3) | (bv & 7u);
            r[3] = min(r[3], max(r[2], key)); r[2] = min(r[2], max(r[1], key)); r[1] = min(r[1], max(r[0], key)); r[0] = min(r[0], key);
        }
        #pragma unroll
        for (int k = 0; k < 8; ++k) {
            const uint32_t w = __reduce_min_sync(~0u, r[0]);
            if (lane == 0) S.wtop[warp][k] = w;
            if (r[0] == w) { r[0] = r[1]; r[1] = r[2]; r[2] = r[3]; r[3] = ~0u; }
        }
        __syncthreads();
        uint32_t* turn = cands + (t & 1) * 512;
        if ((warp & 7) == 0) {
            uint32_t cur = S.wtop[8 * end + (lane >> 2)][lane & 3], alt = S.wtop[8 * end + (lane >> 2)][4 + (lane & 3)];
            uint32_t o[8];
            #pragma unroll
            for (int k = 0; k < 8; ++k) { o[k] = __reduce_min_sync(~0u, cur); if (cur == o[k]) { cur = alt; alt = ~0u; } }
            if (lane == 0) { st_gpu4(turn + (32 * end + c) * 8, make_uint4(o[0], o[1], o[2], o[3])); st_gpu4(turn + (32 * end + c) * 8 + 4, make_uint4(o[4], o[5], o[6], o[7])); }
        }
        group_barrier();
        { uint32_t v; asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(turn + tid) : "memory"); S.arb[tid & 7][tid >> 3] = v; }
        #pragma unroll
        for (int m = 0; m < 2; ++m) S.owner[tid + 512 * m] = ~0u;
        __syncthreads();
        if (warp == 0) {
            int wq[2] = {-1, -1}, wo[2] = {0, 0};
            #pragma unroll 1
            for (int k = 0; k < 8; ++k) {
                if (!__any_sync(~0u, wq[0] < 0 || wq[1] < 0)) break;
                uint32_t v[2], key[2]; bool bid[2];
                #pragma unroll
                for (int e = 0; e < 2; ++e) {
                    v[e] = S.arb[k][32 * e + lane]; bid[e] = wq[e] < 0 && v[e] != ~0u; key[e] = (uint32_t(k) << 24) | ((v[e] >> 13) << 6) | uint32_t(32 * e + lane);
                    if (bid[e]) atomicMin(&S.owner[(v[e] >> 3) & 1023u], key[e]);
                }
                __syncwarp();
                #pragma unroll
                for (int e = 0; e < 2; ++e) if (bid[e] && S.owner[(v[e] >> 3) & 1023u] == key[e]) { wq[e] = int((v[e] >> 3) & 1023u); wo[e] = int(v[e] & 7u); }
                __syncwarp();
            }
            #pragma unroll 1
            for (int e = 0; e < 2; ++e) {
                uint32_t pend = __ballot_sync(~0u, wq[e] < 0);
                #pragma unroll 1
                for (int b = 0; pend && b < 1024; b += 32) {
                    uint32_t av = __ballot_sync(~0u, S.owner[b + lane] == ~0u && !S.used[b + lane]);
                    while (pend && av) {
                        const int q = b + __ffs(int(av)) - 1;
                        if (lane == __ffs(int(pend)) - 1) { wq[e] = q; S.owner[q] = 0u; }
                        pend &= pend - 1; av &= av - 1;
                    }
                    __syncwarp();
                }
            }
            __syncwarp();
            S.used[wq[0]] = 1; S.used[wq[1]] = 1;
            if (lane == c) { put(c, t, S.qv[wq[0]], wo[0], 0, true); put(c, 32 - t, S.qv[wq[1]], wo[1], 1, true); }
        }
        __syncthreads();
    }
    load_rows();
    {
        const uint32_t f = tid < 256 ? reinterpret_cast<const uint32_t*>(S.used)[tid] : ~0u;
        uint32_t fr = 0;
        #pragma unroll
        for (int b = 0; b < 4; ++b) if (((f >> (8 * b)) & 255u) == 0u) fr |= 1u << b;
        int pos = __popc(fr);
        #pragma unroll
        for (int h = 1; h < 32; h <<= 1) { const int u = __shfl_up_sync(~0u, pos, h); if (lane >= h) pos += u; }
        if (lane == 31 && warp < 8) S.cnt[warp] = pos;
        __syncthreads();
        pos -= __popc(fr);
        #pragma unroll
        for (int w = 0; w < 7; ++w) if (w < warp) pos += S.cnt[w];
        while (fr) { S.rq[pos++] = uint16_t(4 * tid + __ffs(int(fr)) - 1); fr &= fr - 1; }
        __syncthreads();
    }
    if (tid < 32) {
        const int q = S.rq[tid]; uint32_t a[4], b[4]; links(0, S.qv[q], a); links(1, S.qv[q], b);
        #pragma unroll
        for (int i = 0; i < 4; ++i) a[i] += b[i];
        const uint32_t v = best_turn(a, S.qdiag[q]);
        asm volatile("st.relaxed.gpu.global.u32 [%0], %1;" :: "l"(close + 32 * c + tid), "r"(v) : "memory");
    }
    group_barrier();
    if (c == 0) {
        #pragma unroll
        for (int m = 0; m < 2; ++m) { const int i = tid + 512 * m; uint32_t v; asm volatile("ld.relaxed.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(close + i) : "memory"); S.mat[i >> 5][i & 31] = v; }
        __syncthreads();
        const uint32_t v0 = S.mat[warp][lane], v1 = S.mat[warp + 16][lane];
        uint32_t ui = 0, uj = 0;
        #pragma unroll 1
        for (int it = 0; it < 32; ++it) {
            uint32_t k = ~0u;
            if (!((uj >> lane) & 1u)) {
                if (!((ui >> warp) & 1u)) k = ((v0 >> 3) << 10) | uint32_t(warp << 5) | uint32_t(lane);
                if (!((ui >> (warp + 16)) & 1u)) k = min(k, ((v1 >> 3) << 10) | uint32_t((warp + 16) << 5) | uint32_t(lane));
            }
            k = __reduce_min_sync(~0u, k);
            if (lane == 0) S.wtop[warp][it & 1] = k;
            __syncthreads();
            k = __reduce_min_sync(~0u, S.wtop[lane & 15][it & 1]);
            const int ring = (k >> 5) & 31, quad = k & 31;
            ui |= 1u << ring; uj |= 1u << quad;
            if (tid == ring) put(ring, 16, S.qv[S.rq[quad]], int(S.mat[ring][quad] & 7u), 0, false);
        }
    }
}
} // namespace tpow_fast

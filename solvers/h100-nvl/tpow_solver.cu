// TPoW-v1 Hopper sm_90a solver:
// - Pure-PTX 3-WG 192x256x256 Cluster<2,8,1> + Cluster<2,1,1> persistent WGMMA (with runtime portable Cluster<2,4,1> fallback)
// - Zero-spill scalar-register WARPGROUP.DEPBAR.LE 0x1 software-pipelined hidden & head WGMMA mainloops
// - Hopper NANOSLEEP.SYNCS (0x989680) hardware mbarrier warp sleep + hoisted 1-instruction cluster stage release
// - L2::evict_first / L2::evict_last cache hints across hidden & head TMA loads + kOffset accumulator bias trick
// - Hardware PRMT/SHF SHA-256 midstates, device digest buffer + async PCIe Copy-Engine D2H overlap, BlockingSync
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cudaTypedefs.h>
#include <cuda_runtime.h>

#include <cstdint>
#include <cstdio>

#include "tpow_solver.h"
#include "tpow_device.cuh"

#ifndef TPOW_FORCE_PORTABLE_CLUSTER
#define TPOW_FORCE_PORTABLE_CLUSTER 0
#endif

#define CK(call)                                                                       \
    do {                                                                               \
        cudaError_t e_ = (call);                                                       \
        if (e_ != cudaSuccess) {                                                       \
            std::fprintf(stderr, "solver: %s:%d %s: %s\n", __FILE__, __LINE__, #call,  \
                         cudaGetErrorString(e_));                                      \
            return -1;                                                                 \
        }                                                                              \
    } while (0)

namespace {

using tpow::DigestMidstate;
using tpow::PrgMidstate;
using tpow::SeedWords;

// Split rows across two concurrent grids on H100 NVL (132 SMs):
// - Main grid: 112 blocks = 7 x 16-block Cluster<2,8,1> (or portable fallback: 14 x 8-block Cluster<2,4,1>)
// - Side grid:  20 blocks = 10 x 2-block Cluster<2,1,1>
constexpr int kMainBlocks = 112;
constexpr int kSideBlocks = 20;
constexpr int kTilesPerBlock = 128;
constexpr int kMainTiles = kMainBlocks * kTilesPerBlock;
constexpr int kSideTiles = kSideBlocks * kTilesPerBlock;
constexpr int kMainRows = kMainTiles / 16 * 192;
constexpr int kRows = kMainRows + kSideTiles / 16 * 192;
// Bundle 4 grids (50,688 units) per host emit/SHA batch.
constexpr int kBundle = 4;
constexpr int kBatchUnits = kBundle * (kRows / 16);
static_assert(kMainTiles % 32 == 0 && kSideTiles % 32 == 0);
static_assert(kMainBlocks % 16 == 0 && kMainBlocks % 8 == 0 && kSideBlocks % 2 == 0);

// ── TMA & WGMMA helpers (CUDA 12.x / 13.x compute_90 + sm_90a safe) ──────────

int make_map(CUtensorMap* map, int8_t* src, unsigned rows, unsigned tile_rows, unsigned width = 4096) {
    void* fn = nullptr;
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    CK(cudaGetDriverEntryPointByVersion("cuTensorMapEncodeTiled", &fn, 12000, cudaEnableDefault, &status));
    if (!fn || status != cudaDriverEntryPointSuccess) return -1;
    auto encode = reinterpret_cast<PFN_cuTensorMapEncodeTiled_v12000>(fn);
    cuuint64_t dims[] = {width, rows};
    cuuint64_t stride[] = {width};
    cuuint32_t box[] = {128, tile_rows}, step[] = {1, 1};
    if (encode(map, CU_TENSOR_MAP_DATA_TYPE_UINT8, 2, src, dims, stride, box, step,
               CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_128B,
               CU_TENSOR_MAP_L2_PROMOTION_L2_128B, CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) != CUDA_SUCCESS) {
        return -1;
    }
    return 0;
}

// Hopper hardware-sleep mbarrier wait (emits NANOSLEEP.SYNCS 0x989680 instead of hot-spinning warps).
[[maybe_unused]] __device__ __forceinline__ void wait_stage(unsigned bar, int parity) {
#if defined(__CUDA_ARCH__) && (__CUDA_ARCH__ >= 900)
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 0x989680;\n"
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
#else
    (void)bar; (void)parity;
#endif
}

[[maybe_unused]] __device__ __forceinline__ void load_activation(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    uint64_t policy;
    asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "l"(policy) : "memory");
#else
    (void)dst; (void)map; (void)k; (void)row; (void)bar;
#endif
}

[[maybe_unused]] __device__ __forceinline__ void load_weight(unsigned dst, const CUtensorMap* map, int k, int row, unsigned bar) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    uint64_t policy;
    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "l"(policy) : "memory");
#else
    (void)dst; (void)map; (void)k; (void)row; (void)bar;
#endif
}

[[maybe_unused]] __device__ __forceinline__ void multicast(unsigned dst, const CUtensorMap* map, int k, int row,
                                          unsigned bar, uint16_t mask, bool weight) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    uint64_t policy;
    if (weight) asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
    else asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(policy));
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                 :: "r"(dst), "l"(map), "r"(k), "r"(row), "r"(bar), "h"(mask), "l"(policy) : "memory");
#else
    (void)dst; (void)map; (void)k; (void)row; (void)bar; (void)mask; (void)weight;
#endif
}

[[maybe_unused]] __device__ __forceinline__ uint64_t descriptor(unsigned start) {
    // K-major, 128 B swizzle, eight rows between core matrices. Offsets in units of 16 B.
    return (1ull << 62) | (64ull << 32) | (1ull << 16) | (start >> 4);
}

[[maybe_unused]] __device__ __forceinline__ void wg_arrive() {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("wgmma.fence.sync.aligned;\n" ::: "memory");
#endif
}

[[maybe_unused]] __device__ __forceinline__ void wg_commit() {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("wgmma.commit_group.sync.aligned;\n" ::: "memory");
#endif
}

template<int N>
__device__ __forceinline__ void wg_wait() {
    static_assert(N >= 0 && N <= 7);
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    asm volatile("wgmma.wait_group.sync.aligned %0;\n" :: "n"(N) : "memory");
#endif
}

[[maybe_unused]] __device__ __forceinline__ void wg_fence_reg(uint32_t& r) {
#if defined(__CUDA_ARCH__)
    asm volatile("" : "+r"(r) :: "memory");
#else
    (void)r;
#endif
}

#define TPOW_FENCE_16(c) do { \
    wg_fence_reg(c##0); wg_fence_reg(c##1); wg_fence_reg(c##2); wg_fence_reg(c##3); \
    wg_fence_reg(c##4); wg_fence_reg(c##5); wg_fence_reg(c##6); wg_fence_reg(c##7); \
    wg_fence_reg(c##8); wg_fence_reg(c##9); wg_fence_reg(c##10); wg_fence_reg(c##11); \
    wg_fence_reg(c##12); wg_fence_reg(c##13); wg_fence_reg(c##14); wg_fence_reg(c##15); \
} while (0)

#define TPOW_FENCE_128(c) do { \
    wg_fence_reg(c##0); wg_fence_reg(c##1); wg_fence_reg(c##2); wg_fence_reg(c##3); \
    wg_fence_reg(c##4); wg_fence_reg(c##5); wg_fence_reg(c##6); wg_fence_reg(c##7); \
    wg_fence_reg(c##8); wg_fence_reg(c##9); wg_fence_reg(c##10); wg_fence_reg(c##11); \
    wg_fence_reg(c##12); wg_fence_reg(c##13); wg_fence_reg(c##14); wg_fence_reg(c##15); \
    wg_fence_reg(c##16); wg_fence_reg(c##17); wg_fence_reg(c##18); wg_fence_reg(c##19); \
    wg_fence_reg(c##20); wg_fence_reg(c##21); wg_fence_reg(c##22); wg_fence_reg(c##23); \
    wg_fence_reg(c##24); wg_fence_reg(c##25); wg_fence_reg(c##26); wg_fence_reg(c##27); \
    wg_fence_reg(c##28); wg_fence_reg(c##29); wg_fence_reg(c##30); wg_fence_reg(c##31); \
    wg_fence_reg(c##32); wg_fence_reg(c##33); wg_fence_reg(c##34); wg_fence_reg(c##35); \
    wg_fence_reg(c##36); wg_fence_reg(c##37); wg_fence_reg(c##38); wg_fence_reg(c##39); \
    wg_fence_reg(c##40); wg_fence_reg(c##41); wg_fence_reg(c##42); wg_fence_reg(c##43); \
    wg_fence_reg(c##44); wg_fence_reg(c##45); wg_fence_reg(c##46); wg_fence_reg(c##47); \
    wg_fence_reg(c##48); wg_fence_reg(c##49); wg_fence_reg(c##50); wg_fence_reg(c##51); \
    wg_fence_reg(c##52); wg_fence_reg(c##53); wg_fence_reg(c##54); wg_fence_reg(c##55); \
    wg_fence_reg(c##56); wg_fence_reg(c##57); wg_fence_reg(c##58); wg_fence_reg(c##59); \
    wg_fence_reg(c##60); wg_fence_reg(c##61); wg_fence_reg(c##62); wg_fence_reg(c##63); \
    wg_fence_reg(c##64); wg_fence_reg(c##65); wg_fence_reg(c##66); wg_fence_reg(c##67); \
    wg_fence_reg(c##68); wg_fence_reg(c##69); wg_fence_reg(c##70); wg_fence_reg(c##71); \
    wg_fence_reg(c##72); wg_fence_reg(c##73); wg_fence_reg(c##74); wg_fence_reg(c##75); \
    wg_fence_reg(c##76); wg_fence_reg(c##77); wg_fence_reg(c##78); wg_fence_reg(c##79); \
    wg_fence_reg(c##80); wg_fence_reg(c##81); wg_fence_reg(c##82); wg_fence_reg(c##83); \
    wg_fence_reg(c##84); wg_fence_reg(c##85); wg_fence_reg(c##86); wg_fence_reg(c##87); \
    wg_fence_reg(c##88); wg_fence_reg(c##89); wg_fence_reg(c##90); wg_fence_reg(c##91); \
    wg_fence_reg(c##92); wg_fence_reg(c##93); wg_fence_reg(c##94); wg_fence_reg(c##95); \
    wg_fence_reg(c##96); wg_fence_reg(c##97); wg_fence_reg(c##98); wg_fence_reg(c##99); \
    wg_fence_reg(c##100); wg_fence_reg(c##101); wg_fence_reg(c##102); wg_fence_reg(c##103); \
    wg_fence_reg(c##104); wg_fence_reg(c##105); wg_fence_reg(c##106); wg_fence_reg(c##107); \
    wg_fence_reg(c##108); wg_fence_reg(c##109); wg_fence_reg(c##110); wg_fence_reg(c##111); \
    wg_fence_reg(c##112); wg_fence_reg(c##113); wg_fence_reg(c##114); wg_fence_reg(c##115); \
    wg_fence_reg(c##116); wg_fence_reg(c##117); wg_fence_reg(c##118); wg_fence_reg(c##119); \
    wg_fence_reg(c##120); wg_fence_reg(c##121); wg_fence_reg(c##122); wg_fence_reg(c##123); \
    wg_fence_reg(c##124); wg_fence_reg(c##125); wg_fence_reg(c##126); wg_fence_reg(c##127); \
} while (0)

#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
#define TPOW_WGMMA_64x256x32(da, db, c, SCALE_D) \
    asm volatile( \
        "{\n.reg .pred p;\nsetp.ne.b32 p, " #SCALE_D ", 0;\n" \
        "wgmma.mma_async.sync.aligned.m64n256k32.s32.s8.s8 " \
        "{%0,%1,%2,%3,%4,%5,%6,%7,%8,%9,%10,%11,%12,%13,%14,%15," \
        "%16,%17,%18,%19,%20,%21,%22,%23,%24,%25,%26,%27,%28,%29,%30,%31," \
        "%32,%33,%34,%35,%36,%37,%38,%39,%40,%41,%42,%43,%44,%45,%46,%47," \
        "%48,%49,%50,%51,%52,%53,%54,%55,%56,%57,%58,%59,%60,%61,%62,%63," \
        "%64,%65,%66,%67,%68,%69,%70,%71,%72,%73,%74,%75,%76,%77,%78,%79," \
        "%80,%81,%82,%83,%84,%85,%86,%87,%88,%89,%90,%91,%92,%93,%94,%95," \
        "%96,%97,%98,%99,%100,%101,%102,%103,%104,%105,%106,%107,%108,%109,%110,%111," \
        "%112,%113,%114,%115,%116,%117,%118,%119,%120,%121,%122,%123,%124,%125,%126,%127}," \
        " %128, %129, p;\n}\n" \
        : "+r"(c##0), "+r"(c##1), "+r"(c##2), "+r"(c##3), "+r"(c##4), "+r"(c##5), "+r"(c##6), "+r"(c##7), \
          "+r"(c##8), "+r"(c##9), "+r"(c##10), "+r"(c##11), "+r"(c##12), "+r"(c##13), "+r"(c##14), "+r"(c##15), \
          "+r"(c##16), "+r"(c##17), "+r"(c##18), "+r"(c##19), "+r"(c##20), "+r"(c##21), "+r"(c##22), "+r"(c##23), \
          "+r"(c##24), "+r"(c##25), "+r"(c##26), "+r"(c##27), "+r"(c##28), "+r"(c##29), "+r"(c##30), "+r"(c##31), \
          "+r"(c##32), "+r"(c##33), "+r"(c##34), "+r"(c##35), "+r"(c##36), "+r"(c##37), "+r"(c##38), "+r"(c##39), \
          "+r"(c##40), "+r"(c##41), "+r"(c##42), "+r"(c##43), "+r"(c##44), "+r"(c##45), "+r"(c##46), "+r"(c##47), \
          "+r"(c##48), "+r"(c##49), "+r"(c##50), "+r"(c##51), "+r"(c##52), "+r"(c##53), "+r"(c##54), "+r"(c##55), \
          "+r"(c##56), "+r"(c##57), "+r"(c##58), "+r"(c##59), "+r"(c##60), "+r"(c##61), "+r"(c##62), "+r"(c##63), \
          "+r"(c##64), "+r"(c##65), "+r"(c##66), "+r"(c##67), "+r"(c##68), "+r"(c##69), "+r"(c##70), "+r"(c##71), \
          "+r"(c##72), "+r"(c##73), "+r"(c##74), "+r"(c##75), "+r"(c##76), "+r"(c##77), "+r"(c##78), "+r"(c##79), \
          "+r"(c##80), "+r"(c##81), "+r"(c##82), "+r"(c##83), "+r"(c##84), "+r"(c##85), "+r"(c##86), "+r"(c##87), \
          "+r"(c##88), "+r"(c##89), "+r"(c##90), "+r"(c##91), "+r"(c##92), "+r"(c##93), "+r"(c##94), "+r"(c##95), \
          "+r"(c##96), "+r"(c##97), "+r"(c##98), "+r"(c##99), "+r"(c##100), "+r"(c##101), "+r"(c##102), "+r"(c##103), \
          "+r"(c##104), "+r"(c##105), "+r"(c##106), "+r"(c##107), "+r"(c##108), "+r"(c##109), "+r"(c##110), "+r"(c##111), \
          "+r"(c##112), "+r"(c##113), "+r"(c##114), "+r"(c##115), "+r"(c##116), "+r"(c##117), "+r"(c##118), "+r"(c##119), \
          "+r"(c##120), "+r"(c##121), "+r"(c##122), "+r"(c##123), "+r"(c##124), "+r"(c##125), "+r"(c##126), "+r"(c##127) \
        : "l"(da), "l"(db))

#define TPOW_WGMMA_64x32x32(da, db, c, SCALE_D) \
    asm volatile( \
        "{\n.reg .pred p;\nsetp.ne.b32 p, " #SCALE_D ", 0;\n" \
        "wgmma.mma_async.sync.aligned.m64n32k32.s32.s8.s8 " \
        "{%0,%1,%2,%3,%4,%5,%6,%7,%8,%9,%10,%11,%12,%13,%14,%15}," \
        " %16, %17, p;\n}\n" \
        : "+r"(c##0), "+r"(c##1), "+r"(c##2), "+r"(c##3), \
          "+r"(c##4), "+r"(c##5), "+r"(c##6), "+r"(c##7), \
          "+r"(c##8), "+r"(c##9), "+r"(c##10), "+r"(c##11), \
          "+r"(c##12), "+r"(c##13), "+r"(c##14), "+r"(c##15) \
        : "l"(da), "l"(db))
#else
#define TPOW_WGMMA_64x256x32(da, db, c, SCALE_D) do { (void)(da); (void)(db); } while (0)
#define TPOW_WGMMA_64x32x32(da, db, c, SCALE_D)  do { (void)(da); (void)(db); } while (0)
#endif

[[maybe_unused]] __device__ __forceinline__ uint32_t pack_top(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    return __byte_perm(__byte_perm(a, b, 0x7373), __byte_perm(c, d, 0x7373), 0x5410);
}

#define TPOW_STORE_GROUP(G, row_r, col_c, lane_id, bias_ptr, y_ptr, \
                         cA0,cA1,cA2,cA3,cA4,cA5,cA6,cA7,cA8,cA9,cA10,cA11,cA12,cA13,cA14,cA15, \
                         cB0,cB1,cB2,cB3,cB4,cB5,cB6,cB7,cB8,cB9,cB10,cB11,cB12,cB13,cB14,cB15) do { \
    uint2 b0 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 0*8 + (lane_id)*2); \
    uint2 b1 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 1*8 + (lane_id)*2); \
    uint2 b2 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 2*8 + (lane_id)*2); \
    uint2 b3 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 3*8 + (lane_id)*2); \
    uint2 b4 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 4*8 + (lane_id)*2); \
    uint2 b5 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 5*8 + (lane_id)*2); \
    uint2 b6 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 6*8 + (lane_id)*2); \
    uint2 b7 = *reinterpret_cast<const uint2*>((bias_ptr) + (G)*64 + 7*8 + (lane_id)*2); \
    uint4 z0 = make_uint4( \
        pack_top(cA0*tpow::Q_MUL+b0.x, cA1*tpow::Q_MUL+b0.y, cA4*tpow::Q_MUL+b1.x, cA5*tpow::Q_MUL+b1.y), \
        pack_top(cA8*tpow::Q_MUL+b2.x, cA9*tpow::Q_MUL+b2.y, cA12*tpow::Q_MUL+b3.x, cA13*tpow::Q_MUL+b3.y), \
        pack_top(cB0*tpow::Q_MUL+b4.x, cB1*tpow::Q_MUL+b4.y, cB4*tpow::Q_MUL+b5.x, cB5*tpow::Q_MUL+b5.y), \
        pack_top(cB8*tpow::Q_MUL+b6.x, cB9*tpow::Q_MUL+b6.y, cB12*tpow::Q_MUL+b7.x, cB13*tpow::Q_MUL+b7.y)); \
    uint4 z1 = make_uint4( \
        pack_top(cA2*tpow::Q_MUL+b0.x, cA3*tpow::Q_MUL+b0.y, cA6*tpow::Q_MUL+b1.x, cA7*tpow::Q_MUL+b1.y), \
        pack_top(cA10*tpow::Q_MUL+b2.x, cA11*tpow::Q_MUL+b2.y, cA14*tpow::Q_MUL+b3.x, cA15*tpow::Q_MUL+b3.y), \
        pack_top(cB2*tpow::Q_MUL+b4.x, cB3*tpow::Q_MUL+b4.y, cB6*tpow::Q_MUL+b5.x, cB7*tpow::Q_MUL+b5.y), \
        pack_top(cB10*tpow::Q_MUL+b6.x, cB11*tpow::Q_MUL+b6.y, cB14*tpow::Q_MUL+b7.x, cB15*tpow::Q_MUL+b7.y)); \
    int ch_ = (col_c) + (G)*64; \
    size_t pr0_ = size_t(ch_ / 128) * size_t(kRows) + size_t(row_r); \
    size_t pr1_ = pr0_ + 8u; \
    int8_t* dst0_ = (y_ptr) + pr0_ * 128u + (ch_ % 128) + (lane_id) * 16; \
    int8_t* dst1_ = (y_ptr) + pr1_ * 128u + (ch_ % 128) + (lane_id) * 16; \
    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};" :: "l"(dst0_), "r"(z0.x), "r"(z0.y), "r"(z0.z), "r"(z0.w) : "memory"); \
    asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};" :: "l"(dst1_), "r"(z1.x), "r"(z1.y), "r"(z1.z), "r"(z1.w) : "memory"); \
} while (0)

#define TPOW_EPILOGUE_128(row_r, col_c, lane_id, bias_ptr, y_ptr, c) do { \
    TPOW_STORE_GROUP(0, row_r, col_c, lane_id, bias_ptr, y_ptr, \
                     c##0,c##1,c##2,c##3,c##4,c##5,c##6,c##7,c##8,c##9,c##10,c##11,c##12,c##13,c##14,c##15, \
                     c##16,c##17,c##18,c##19,c##20,c##21,c##22,c##23,c##24,c##25,c##26,c##27,c##28,c##29,c##30,c##31); \
    TPOW_STORE_GROUP(1, row_r, col_c, lane_id, bias_ptr, y_ptr, \
                     c##32,c##33,c##34,c##35,c##36,c##37,c##38,c##39,c##40,c##41,c##42,c##43,c##44,c##45,c##46,c##47, \
                     c##48,c##49,c##50,c##51,c##52,c##53,c##54,c##55,c##56,c##57,c##58,c##59,c##60,c##61,c##62,c##63); \
    TPOW_STORE_GROUP(2, row_r, col_c, lane_id, bias_ptr, y_ptr, \
                     c##64,c##65,c##66,c##67,c##68,c##69,c##70,c##71,c##72,c##73,c##74,c##75,c##76,c##77,c##78,c##79, \
                     c##80,c##81,c##82,c##83,c##84,c##85,c##86,c##87,c##88,c##89,c##90,c##91,c##92,c##93,c##94,c##95); \
    TPOW_STORE_GROUP(3, row_r, col_c, lane_id, bias_ptr, y_ptr, \
                     c##96,c##97,c##98,c##99,c##100,c##101,c##102,c##103,c##104,c##105,c##106,c##107,c##108,c##109,c##110,c##111, \
                     c##112,c##113,c##114,c##115,c##116,c##117,c##118,c##119,c##120,c##121,c##122,c##123,c##124,c##125,c##126,c##127); \
} while (0)

// K=64 embed.
__global__ void __launch_bounds__(128) embed(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
                                             const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    __shared__ __align__(1024) unsigned char storage[(64 + 256) * 64];
    unsigned base = __cvta_generic_to_shared(storage);
    int tid = threadIdx.x;
    int row = blockIdx.x / 16 * 64;
    int col = blockIdx.x % 16 * 256;
    int offset = 16 * tid;
    int swizzled = offset ^ ((offset >> 3) & 48);
    #pragma unroll
    for (int i = 0; i < 10; ++i) {
        const int8_t* src = i < 2 ? x + size_t(row) * 64u + i * 2048 : w + size_t(col) * 64u + (i - 2) * 2048;
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                     :: "r"(base + swizzled + i * 2048), "l"(src + offset) : "memory");
    }
    asm volatile("cp.async.commit_group; cp.async.wait_group 0; fence.proxy.async.shared::cta;" ::: "memory");
    __syncthreads();
    uint64_t a = (2ull << 62) | (32ull << 32) | (1ull << 16) | (base >> 4);
    uint64_t b = a + 4096 / 16;

    uint32_t
        c0=0,c1=0,c2=0,c3=0,c4=0,c5=0,c6=0,c7=0,c8=0,c9=0,c10=0,c11=0,c12=0,c13=0,c14=0,c15=0,
        c16=0,c17=0,c18=0,c19=0,c20=0,c21=0,c22=0,c23=0,c24=0,c25=0,c26=0,c27=0,c28=0,c29=0,c30=0,c31=0,
        c32=0,c33=0,c34=0,c35=0,c36=0,c37=0,c38=0,c39=0,c40=0,c41=0,c42=0,c43=0,c44=0,c45=0,c46=0,c47=0,
        c48=0,c49=0,c50=0,c51=0,c52=0,c53=0,c54=0,c55=0,c56=0,c57=0,c58=0,c59=0,c60=0,c61=0,c62=0,c63=0,
        c64=0,c65=0,c66=0,c67=0,c68=0,c69=0,c70=0,c71=0,c72=0,c73=0,c74=0,c75=0,c76=0,c77=0,c78=0,c79=0,
        c80=0,c81=0,c82=0,c83=0,c84=0,c85=0,c86=0,c87=0,c88=0,c89=0,c90=0,c91=0,c92=0,c93=0,c94=0,c95=0,
        c96=0,c97=0,c98=0,c99=0,c100=0,c101=0,c102=0,c103=0,c104=0,c105=0,c106=0,c107=0,c108=0,c109=0,c110=0,c111=0,
        c112=0,c113=0,c114=0,c115=0,c116=0,c117=0,c118=0,c119=0,c120=0,c121=0,c122=0,c123=0,c124=0,c125=0,c126=0,c127=0;

    wg_arrive();
    TPOW_WGMMA_64x256x32(a, b, c, 0);
    TPOW_WGMMA_64x256x32(a + 2, b + 2, c, 1);
    wg_commit();
    wg_wait<0>();
    TPOW_FENCE_128(c);

    int r = row + tid / 32 * 16 + (tid & 31) / 4;
    int lane = tid & 3;
    const uint32_t* bias_col = bias + col;
    TPOW_EPILOGUE_128(r, col, lane, bias_col, y, c);
#else
    (void)x; (void)w; (void)bias; (void)y;
#endif
}

// Offset each partial sum to suppress high-bit toggling power on random INT8 data.
constexpr uint32_t kOffset = 1376256;
static_assert((1u << 26) + kOffset < (1u << 31));
constexpr int kStages = 2;
constexpr int kPanelBytes = (192 + 256) * 128;
constexpr int kStageBytes = kPanelBytes * 2;
constexpr int kBiasOffset = kStages * (kStageBytes + 16);
constexpr int kBiasBytes = 256 * sizeof(uint32_t);
constexpr int kSmem = kBiasOffset + kBiasBytes;

// Supports N=8 (16-CTA cluster, 112 main blocks), N=4 (portable 8-CTA cluster fallback, 112 main blocks),
// and N=1 (2-CTA cluster, 20 side blocks).
template<int M, int N>
__global__ void __launch_bounds__(384) __cluster_dims__(M * N, 1, 1)
hidden(const __grid_constant__ CUtensorMap x,
       const __grid_constant__ CUtensorMap w,
       const uint32_t* __restrict__ bias, int8_t* __restrict__ y) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    extern __shared__ __align__(1024) unsigned char storage[];
    static_assert(M == 2 && (N == 1 || N == 4 || N == 8));
    constexpr int kTiles = N == 1 ? kSideTiles : kMainTiles;
    constexpr int kFirstRow = N == 1 ? kMainRows : 0;
    constexpr int kXPart = 96;
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + kStages * kStageBytes, empty = ready + 8 * kStages;
    const int tid = threadIdx.x;
    auto* cached = reinterpret_cast<uint32_t*>(storage + kBiasOffset);
    int consumers = blockIdx.x / M % N < 4 ? M + N - 1 : M;
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < kStages; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(3 * consumers));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    // Precompute cluster stage-release peer target once per CTA.
    const int lane128 = tid & 127;
    const int rank = blockIdx.x % (M * N);
    const bool is_rel_peer = (lane128 < M * N) &&
                             (((lane128 / M < 4) && (lane128 % M == rank % M)) || (lane128 / M == rank / M));
    unsigned peer_empty0 = 0;
    if (is_rel_peer) {
        asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(peer_empty0) : "r"(empty), "r"(lane128));
    }
    auto release_s = [&](int s) {
        if (is_rel_peer) {
            asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(peer_empty0 + s * 8) : "memory");
        }
    };

    const int r_cta = blockIdx.x % M;
    const int c_cta = blockIdx.x / M % N;

    auto issue_coords = [&](int row, int col, int base_panel, int t, bool wait_empty, bool fetch_bias) {
        if (tid == 0) {
            const int s = t & 1;
            const unsigned dst = base + s * kStageBytes;
            const unsigned bar = ready + 8 * s;
            if (wait_empty) {
                wait_stage(empty + 8 * s, 1 ^ ((t >> 1) & 1));
            }
            asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                         :: "r"(bar), "r"(kStageBytes + (fetch_bias ? kBiasBytes : 0)) : "memory");
            if (fetch_bias) {
                asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                             "[%0], [%1], %3, [%2];"
                             :: "r"(unsigned(__cvta_generic_to_shared(cached))),
                                "l"(bias + col), "r"(bar), "n"(kBiasBytes) : "memory");
            }
            const int panel = (base_panel + 2 * t) & 31;
            if constexpr (N == 1) {
                load_activation(dst, &x, 0, panel * kRows + row, bar);
                load_activation(dst + kPanelBytes, &x, 0, (panel + 1) * kRows + row, bar);
            } else {
                constexpr unsigned rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
                if (c_cta < 4) {
                    int half = c_cta / 2, offset = (c_cta & 1) * kXPart;
                    multicast(dst + half * kPanelBytes + offset * 128, &x, 0,
                              (panel + half) * kRows + row + offset, bar, rowMask << r_cta, false);
                }
            }
            multicast(dst + r_cta * kPanelBytes + 192 * 128, &w, 0,
                      (panel + r_cta) * 4096 + col, bar, ((1u << M) - 1) << (M * c_cta), true);
        }
    };

    if (int(blockIdx.x) < kTiles) {
        const int row0 = kFirstRow + (int(blockIdx.x) / (16 * M) * M + int(blockIdx.x) % M) * 192;
        const int col0 = (int(blockIdx.x) / M) % 16 * 256;
        const int bp0 = ((int(blockIdx.x) / (16 * M)) * 8) & 31;
        issue_coords(row0, col0, bp0, 0, false, false);
        issue_coords(row0, col0, bp0, 1, false, false);
    }

    const int wg = __shfl_sync(0xffffffff, tid / 128, 0);

    for (int tile = blockIdx.x; tile < kTiles; tile += gridDim.x) {
        const int row = kFirstRow + (tile / (16 * M) * M + tile % M) * 192;
        const int col = (tile / M) % 16 * 256;
        const int bp = ((tile / (16 * M)) * 8) & 31;

        uint32_t
            c0=kOffset,c1=kOffset,c2=kOffset,c3=kOffset,c4=kOffset,c5=kOffset,c6=kOffset,c7=kOffset,
            c8=kOffset,c9=kOffset,c10=kOffset,c11=kOffset,c12=kOffset,c13=kOffset,c14=kOffset,c15=kOffset,
            c16=kOffset,c17=kOffset,c18=kOffset,c19=kOffset,c20=kOffset,c21=kOffset,c22=kOffset,c23=kOffset,
            c24=kOffset,c25=kOffset,c26=kOffset,c27=kOffset,c28=kOffset,c29=kOffset,c30=kOffset,c31=kOffset,
            c32=kOffset,c33=kOffset,c34=kOffset,c35=kOffset,c36=kOffset,c37=kOffset,c38=kOffset,c39=kOffset,
            c40=kOffset,c41=kOffset,c42=kOffset,c43=kOffset,c44=kOffset,c45=kOffset,c46=kOffset,c47=kOffset,
            c48=kOffset,c49=kOffset,c50=kOffset,c51=kOffset,c52=kOffset,c53=kOffset,c54=kOffset,c55=kOffset,
            c56=kOffset,c57=kOffset,c58=kOffset,c59=kOffset,c60=kOffset,c61=kOffset,c62=kOffset,c63=kOffset,
            c64=kOffset,c65=kOffset,c66=kOffset,c67=kOffset,c68=kOffset,c69=kOffset,c70=kOffset,c71=kOffset,
            c72=kOffset,c73=kOffset,c74=kOffset,c75=kOffset,c76=kOffset,c77=kOffset,c78=kOffset,c79=kOffset,
            c80=kOffset,c81=kOffset,c82=kOffset,c83=kOffset,c84=kOffset,c85=kOffset,c86=kOffset,c87=kOffset,
            c88=kOffset,c89=kOffset,c90=kOffset,c91=kOffset,c92=kOffset,c93=kOffset,c94=kOffset,c95=kOffset,
            c96=kOffset,c97=kOffset,c98=kOffset,c99=kOffset,c100=kOffset,c101=kOffset,c102=kOffset,c103=kOffset,
            c104=kOffset,c105=kOffset,c106=kOffset,c107=kOffset,c108=kOffset,c109=kOffset,c110=kOffset,c111=kOffset,
            c112=kOffset,c113=kOffset,c114=kOffset,c115=kOffset,c116=kOffset,c117=kOffset,c118=kOffset,c119=kOffset,
            c120=kOffset,c121=kOffset,c122=kOffset,c123=kOffset,c124=kOffset,c125=kOffset,c126=kOffset,c127=kOffset;

        #define TPOW_ISSUE_8_MMA(stage_addr) do { \
            unsigned s0_ = (stage_addr); \
            unsigned s1_ = (stage_addr) + kPanelBytes; \
            TPOW_WGMMA_64x256x32(descriptor(s0_ + wg * 64 * 128 + 0),  descriptor(s0_ + 192 * 128 + 0),  c, 1); \
            TPOW_WGMMA_64x256x32(descriptor(s0_ + wg * 64 * 128 + 32), descriptor(s0_ + 192 * 128 + 32), c, 1); \
            TPOW_WGMMA_64x256x32(descriptor(s0_ + wg * 64 * 128 + 64), descriptor(s0_ + 192 * 128 + 64), c, 1); \
            TPOW_WGMMA_64x256x32(descriptor(s0_ + wg * 64 * 128 + 96), descriptor(s0_ + 192 * 128 + 96), c, 1); \
            TPOW_WGMMA_64x256x32(descriptor(s1_ + wg * 64 * 128 + 0),  descriptor(s1_ + 192 * 128 + 0),  c, 1); \
            TPOW_WGMMA_64x256x32(descriptor(s1_ + wg * 64 * 128 + 32), descriptor(s1_ + 192 * 128 + 32), c, 1); \
            TPOW_WGMMA_64x256x32(descriptor(s1_ + wg * 64 * 128 + 64), descriptor(s1_ + 192 * 128 + 64), c, 1); \
            TPOW_WGMMA_64x256x32(descriptor(s1_ + wg * 64 * 128 + 96), descriptor(s1_ + 192 * 128 + 96), c, 1); \
        } while (0)

        // Prologue t = 0 (s = 0)
        wait_stage(ready, 0);
        TPOW_FENCE_128(c);
        wg_arrive();
        TPOW_ISSUE_8_MMA(base);
        wg_commit();
        TPOW_FENCE_128(c);

        // Peeled t = 1 (s = 1): prefetches next_t = 2 along with cached bias
        wait_stage(ready + 8, 0);
        TPOW_FENCE_128(c);
        wg_arrive();
        TPOW_ISSUE_8_MMA(base + kStageBytes);
        wg_commit();
        wg_wait<1>();
        TPOW_FENCE_128(c);
        release_s(0);
        issue_coords(row, col, bp, 2, true, true);

        // Steady-state pipelined K-loop: t = 2 .. 14 (no bias fetch, invariant tile coords)
        #pragma unroll 1
        for (int t = 2; t < 15; ++t) {
            const int s = t & 1;
            const int prev_s = s ^ 1;
            wait_stage(ready + 8 * s, (t >> 1) & 1);
            TPOW_FENCE_128(c);
            wg_arrive();
            TPOW_ISSUE_8_MMA(base + s * kStageBytes);
            wg_commit();
            wg_wait<1>();
            TPOW_FENCE_128(c);
            release_s(prev_s);
            issue_coords(row, col, bp, t + 1, true, false);
        }

        // Peeled t = 15 (s = 1): prefetches (next_tile, t = 0) into s = 0, then drains and prefetches (next_tile, t = 1)
        const int next_tile = tile + int(gridDim.x);
        int next_row = 0, next_col = 0, next_bp = 0;
        if (next_tile < kTiles) {
            next_row = kFirstRow + (next_tile / (16 * M) * M + next_tile % M) * 192;
            next_col = (next_tile / M) % 16 * 256;
            next_bp = ((next_tile / (16 * M)) * 8) & 31;
        }

        wait_stage(ready + 8, 1);
        TPOW_FENCE_128(c);
        wg_arrive();
        TPOW_ISSUE_8_MMA(base + kStageBytes);
        wg_commit();
        wg_wait<1>();
        TPOW_FENCE_128(c);
        release_s(0);
        if (next_tile < kTiles) {
            issue_coords(next_row, next_col, next_bp, 0, true, false);
        }

        wg_wait<0>();
        TPOW_FENCE_128(c);
        release_s(1);
        if (next_tile < kTiles) {
            issue_coords(next_row, next_col, next_bp, 1, true, false);
        }

        #undef TPOW_ISSUE_8_MMA

        int r = row + tid / 32 * 16 + (tid & 31) / 4;
        int lane = tid & 3;
        TPOW_EPILOGUE_128(r, col, lane, cached, y, c);
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
        asm volatile("bar.sync %0, 128;" :: "r"(wg + 1) : "memory");
    }
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
#else
    (void)x; (void)w; (void)bias; (void)y;
#endif
}

// 32-channel head projection with L2::evict_first activation streaming & wg_wait<1> pipelining.
constexpr int kHeadStage = (64 + 32) * 128;
constexpr int kHeadSmem = 3 * (kHeadStage + 16);
__global__ void __launch_bounds__(160, 6) head(const __grid_constant__ CUtensorMap x,
                                                const __grid_constant__ CUtensorMap w,
                                                const uint32_t* __restrict__ bias,
                                                int8_t* __restrict__ y) {
#if defined(__CUDA_ARCH_FEAT_SM90_ALL)
    extern __shared__ __align__(1024) unsigned char storage[];
    unsigned base = __cvta_generic_to_shared(storage);
    unsigned ready = base + 3 * kHeadStage, empty = ready + 24;
    int tid = threadIdx.x;
    int row = blockIdx.x * 64;
    if (tid == 128) {
        #pragma unroll
        for (int s = 0; s < 3; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(empty + s * 8));
        }
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    __syncthreads();
    if (tid >= 128) {
        if (tid == 128) {
            #pragma unroll 3
            for (int t = 0; t < 32; ++t) {
                unsigned bar = ready + 8 * (t % 3);
                unsigned addr = base + (t % 3) * kHeadStage;
                if (t >= 3) wait_stage(empty + 8 * (t % 3), (t / 3 - 1) & 1);
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                             :: "r"(bar), "r"(kHeadStage) : "memory");
                load_activation(addr, &x, 0, t * kRows + row, bar);
                load_weight(addr + 64 * 128, &w, t * 128, 0, bar);
            }
        }
        return;
    }

    uint32_t c0=0,c1=0,c2=0,c3=0,c4=0,c5=0,c6=0,c7=0,c8=0,c9=0,c10=0,c11=0,c12=0,c13=0,c14=0,c15=0;

    // Prologue t = 0 (s = 0)
    wait_stage(ready, 0);
    TPOW_FENCE_16(c);
    wg_arrive();
    TPOW_WGMMA_64x32x32(descriptor(base + 0),  descriptor(base + 64 * 128 + 0),  c, 0);
    TPOW_WGMMA_64x32x32(descriptor(base + 32), descriptor(base + 64 * 128 + 32), c, 1);
    TPOW_WGMMA_64x32x32(descriptor(base + 64), descriptor(base + 64 * 128 + 64), c, 1);
    TPOW_WGMMA_64x32x32(descriptor(base + 96), descriptor(base + 64 * 128 + 96), c, 1);
    wg_commit();
    TPOW_FENCE_16(c);

    #pragma unroll 3
    for (int t = 1; t < 32; ++t) {
        const int s = t % 3;
        const int prev_s = (t - 1) % 3;
        const unsigned addr = base + s * kHeadStage;
        wait_stage(ready + 8 * s, (t / 3) & 1);
        TPOW_FENCE_16(c);
        wg_arrive();
        TPOW_WGMMA_64x32x32(descriptor(addr + 0),  descriptor(addr + 64 * 128 + 0),  c, 1);
        TPOW_WGMMA_64x32x32(descriptor(addr + 32), descriptor(addr + 64 * 128 + 32), c, 1);
        TPOW_WGMMA_64x32x32(descriptor(addr + 64), descriptor(addr + 64 * 128 + 64), c, 1);
        TPOW_WGMMA_64x32x32(descriptor(addr + 96), descriptor(addr + 64 * 128 + 96), c, 1);
        wg_commit();
        wg_wait<1>();
        TPOW_FENCE_16(c);
        if (tid == 0) {
            asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                         :: "r"(empty + 8 * prev_s) : "memory");
        }
    }

    wg_wait<0>();
    TPOW_FENCE_16(c);
    if (tid == 0) {
        asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];"
                     :: "r"(empty + 8 * (31 % 3)) : "memory");
    }

    int r = row + tid / 32 * 16 + (tid & 31) / 4;
    int col_lane = 2 * (tid & 3);
    #define TPOW_HEAD_STORE(J, p00, p01, p10, p11) do { \
        int col_ = 8 * (J) + col_lane; \
        uint2 b_ = *reinterpret_cast<const uint2*>(bias + col_); \
        uint32_t v0_ = __byte_perm((p00) * tpow::Q_MUL + b_.x, (p01) * tpow::Q_MUL + b_.y, 0x7373); \
        uint32_t v1_ = __byte_perm((p10) * tpow::Q_MUL + b_.x, (p11) * tpow::Q_MUL + b_.y, 0x7373); \
        *reinterpret_cast<uint16_t*>(y + size_t(r) * 32u + col_) = uint16_t(v0_); \
        *reinterpret_cast<uint16_t*>(y + size_t(r + 8) * 32u + col_) = uint16_t(v1_); \
    } while (0)
    TPOW_HEAD_STORE(0, c0, c1, c2, c3);
    TPOW_HEAD_STORE(1, c4, c5, c6, c7);
    TPOW_HEAD_STORE(2, c8, c9, c10, c11);
    TPOW_HEAD_STORE(3, c12, c13, c14, c15);
    #undef TPOW_HEAD_STORE
#else
    (void)x; (void)w; (void)bias; (void)y;
#endif
}

// PRG fill kernel using precomputed 11-round PrgMidstate.
__global__ void __launch_bounds__(256)
prg_fill_kernel(PrgMidstate mid, uint32_t stream, uint64_t first_block,
                uint64_t n_bytes, uint8_t* __restrict__ out) {
    uint64_t blk = blockIdx.x * uint64_t(blockDim.x) + threadIdx.x;
    uint64_t off = blk * 32;
    if (off >= n_bytes) return;
    uint32_t w[8];
    uint64_t counter = blk;
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(4)) {
        counter = (blk / 4 % 4096) * 128 + (blk / (4 * 4096)) * 4 + blk % 4;
    }
    tpow::prg_block_mid(mid, first_block + counter, w);
    #pragma unroll
    for (auto& v : w) v = tpow::bswap32(v);
    if (stream >= tpow::stream_b(0) && stream <= tpow::stream_b(5)) {
        #pragma unroll
        for (auto& v : w) {
            if (stream > tpow::stream_b(0) && stream < tpow::stream_b(5)) v -= kOffset;
            v *= tpow::Q_MUL;
        }
    }
    if (stream >= tpow::stream_w(1) && stream <= tpow::stream_w(5)) {
        uint32_t packed[8];
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            packed[4 * i]     = __byte_perm(w[i],     w[2 + i], 0x5410);
            packed[4 * i + 1] = __byte_perm(w[4 + i], w[6 + i], 0x5410);
            packed[4 * i + 2] = __byte_perm(w[i],     w[2 + i], 0x7632);
            packed[4 * i + 3] = __byte_perm(w[4 + i], w[6 + i], 0x7632);
        }
        #pragma unroll
        for (int i = 0; i < 4; ++i) {
            uint2 z = make_uint2(packed[2 * i], packed[2 * i + 1]);
            reinterpret_cast<uint2*>(out + (off & ~uint64_t(63)))[2 * i + (blk & 1)] = z;
        }
        return;
    }
    reinterpret_cast<uint4*>(out + off)[0] = make_uint4(w[0], w[1], w[2], w[3]);
    reinterpret_cast<uint4*>(out + off)[1] = make_uint4(w[4], w[5], w[6], w[7]);
}

// Fast 128-thread/block SHA-256 unit digest using precomputed 10-round DigestMidstate.
__global__ void __launch_bounds__(128)
digest_v1_kernel(DigestMidstate mid, uint64_t first_unit, uint32_t units,
                 const int8_t* __restrict__ y, uint8_t* __restrict__ out) {
    uint32_t i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= units) return;
    const uint32_t* p = reinterpret_cast<const uint32_t*>(y) + size_t(i) * 128u;
    uint8_t dig[16];
    tpow::unit_digest_512_mid(mid, first_unit + uint64_t(i), p, dig);
    reinterpret_cast<uint4*>(out)[i] = *reinterpret_cast<const uint4*>(dig);
}

// ── solver state ─────────────────────────────────────────────────────────────

struct LayerDev {
    int out = 0, in = 0;
    int8_t* w = nullptr;
    uint32_t* b = nullptr;
};

struct State {
    tpow_params_t p{};
    CUtensorMap head_x, head_w;
    CUtensorMap main_x[2], side_x[2], wmap[4];
    cudaStream_t stream = nullptr;
    cudaStream_t side = nullptr;
    cudaStream_t aux = nullptr;
    cudaStream_t d2h = nullptr;
    cudaEvent_t input_ready = nullptr, side_done = nullptr, launched = nullptr;
    cudaEvent_t w_ready[6] = {};
    bool use_cluster16 = false;
    LayerDev layers[6];
    int8_t* headOut = nullptr;
    int8_t* x0 = nullptr;
    int8_t* act[2] = {nullptr, nullptr};
    uint8_t* ddig[2] = {nullptr, nullptr};
    uint8_t* hdig[2] = {nullptr, nullptr};
    cudaEvent_t dig_ready[2] = {nullptr, nullptr};
    cudaEvent_t done[2] = {nullptr, nullptr};
} S;

int prg_fill(const SeedWords& sw, uint32_t stream_id, uint64_t first_block,
             uint64_t n_bytes, void* out, cudaStream_t st) {
    uint64_t blocks = (n_bytes + 31) / 32;
    unsigned grid = unsigned((blocks + 255) / 256);
    PrgMidstate mid = tpow::make_prg_midstate(sw, stream_id);
    prg_fill_kernel<<<grid, 256, 0, st>>>(mid, stream_id, first_block, n_bytes, static_cast<uint8_t*>(out));
    CK(cudaGetLastError());
    return 0;
}

int make_model(const SeedWords& sw, cudaStream_t st, bool record_events) {
    for (unsigned l = 0; l < 6; ++l) {
        const LayerDev& L = S.layers[l];
        if (prg_fill(sw, tpow::stream_w(l), 0, uint64_t(L.out) * L.in, L.w, st)) return -1;
        if (prg_fill(sw, tpow::stream_b(l), 0, uint64_t(L.out) * 4, L.b, st)) return -1;
        if (record_events) {
            CK(cudaEventRecord(S.w_ready[l], st));
        }
    }
    return 0;
}

int compute_batch(const SeedWords& sw, const DigestMidstate& dmid,
                  uint64_t first_unit, int slot, unsigned valid, bool wait_weights) {
    const tpow_params_t& p = S.p;
    const uint64_t first_row = first_unit * p.m;
    if (prg_fill(sw, tpow::STREAM_X, first_row * (p.e / 32), uint64_t(valid) * p.m * p.e, S.x0, S.stream))
        return -1;
    for (unsigned off = 0; off < valid; off += kRows / 16) {
        if (wait_weights && off == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[0], 0));
        }
        embed<<<kRows / 64 * 16, 128, 0, S.stream>>>(
            S.x0 + size_t(off) * 1024u, S.layers[0].w, S.layers[0].b, S.act[0]);
        CK(cudaGetLastError());

        for (int j = 0; j < 4; ++j) {
            if (wait_weights && off == 0) {
                CK(cudaStreamWaitEvent(S.stream, S.w_ready[j + 1], 0));
            }
            CK(cudaEventRecord(S.input_ready, S.stream));
            CK(cudaStreamWaitEvent(S.side, S.input_ready, 0));

            cudaLaunchAttribute attr{};
            attr.id = cudaLaunchAttributeLaunchCompletionEvent;
            attr.val.launchCompletionEvent.event = S.launched;
            cudaLaunchConfig_t cfg{};
            cfg.gridDim = kMainBlocks;
            cfg.blockDim = 384;
            cfg.dynamicSmemBytes = kSmem;
            cfg.stream = S.stream;
            cfg.attrs = &attr;
            cfg.numAttrs = 1;
            if (S.use_cluster16) {
                CK(cudaLaunchKernelEx(&cfg, hidden<2, 8>, S.main_x[j & 1], S.wmap[j],
                                      S.layers[j + 1].b, S.act[1 - (j & 1)]));
            } else {
                CK(cudaLaunchKernelEx(&cfg, hidden<2, 4>, S.main_x[j & 1], S.wmap[j],
                                      S.layers[j + 1].b, S.act[1 - (j & 1)]));
            }
            CK(cudaStreamWaitEvent(S.side, S.launched, 0));
            hidden<2, 1><<<kSideBlocks, 384, kSmem, S.side>>>(
                S.side_x[j & 1], S.wmap[j], S.layers[j + 1].b, S.act[1 - (j & 1)]);
            CK(cudaGetLastError());
            CK(cudaEventRecord(S.side_done, S.side));
            CK(cudaStreamWaitEvent(S.stream, S.side_done, 0));
        }

        if (wait_weights && off == 0) {
            CK(cudaStreamWaitEvent(S.stream, S.w_ready[5], 0));
        }
        head<<<kRows / 64, 160, kHeadSmem, S.stream>>>(
            S.head_x, S.head_w, S.layers[5].b, S.headOut + size_t(off) * 512u);
        CK(cudaGetLastError());
    }
    digest_v1_kernel<<<(valid + 127) / 128, 128, 0, S.stream>>>(
        dmid, first_unit, valid, S.headOut, S.ddig[slot]);
    CK(cudaGetLastError());
    CK(cudaEventRecord(S.dig_ready[slot], S.stream));
    CK(cudaStreamWaitEvent(S.d2h, S.dig_ready[slot], 0));
    CK(cudaMemcpyAsync(S.hdig[slot], S.ddig[slot], size_t(valid) * 16u,
                       cudaMemcpyDeviceToHost, S.d2h));
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    S.p = *params;
    const tpow_params_t& p = S.p;
    if (p.e != 64 || p.d != 4096 || p.h != 32 || p.m != 16 || p.hidden_layers != 4) return -1;
    (void)cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    (void)cudaGetLastError();
    CK(cudaSetDevice(0));
    CK(cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.side, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.aux, cudaStreamNonBlocking));
    CK(cudaStreamCreateWithFlags(&S.d2h, cudaStreamNonBlocking));

    const int nl = int(p.hidden_layers) + 2;
    for (int l = 0; l < nl; ++l) {
        LayerDev& L = S.layers[l];
        L.out = l == 0 ? int(p.d) : (l <= int(p.hidden_layers) ? int(p.d) : int(p.h));
        L.in = l == 0 ? int(p.e) : int(p.d);
        CK(cudaMalloc(&L.w, size_t(L.out) * L.in));
        CK(cudaMalloc(&L.b, size_t(L.out) * 4));
        CK(cudaEventCreateWithFlags(&S.w_ready[l], cudaEventDisableTiming));
    }
    CK(cudaMalloc(&S.headOut, size_t(kBatchUnits) * 512));
    CK(cudaMalloc(&S.x0, size_t(kBatchUnits) * 1024));
    CK(cudaMalloc(&S.act[0], size_t(kRows) * p.d));
    CK(cudaMalloc(&S.act[1], size_t(kRows) * p.d));
    for (int i = 0; i < 2; ++i) {
        CK(cudaMalloc(&S.ddig[i], size_t(kBatchUnits) * 16));
        CK(cudaMallocHost(&S.hdig[i], size_t(kBatchUnits) * 16));
        CK(cudaEventCreateWithFlags(&S.dig_ready[i], cudaEventDisableTiming));
        CK(cudaEventCreateWithFlags(&S.done[i], cudaEventDisableTiming | cudaEventBlockingSync));
    }
    CK(cudaEventCreateWithFlags(&S.launched, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.input_ready, cudaEventDisableTiming));
    CK(cudaEventCreateWithFlags(&S.side_done, cudaEventDisableTiming));

    CK(cudaFuncSetAttribute(head, cudaFuncAttributeMaxDynamicSharedMemorySize, kHeadSmem));
    CK(cudaFuncSetAttribute(hidden<2, 1>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));
    CK(cudaFuncSetAttribute(hidden<2, 4>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem));

    // Probe non-portable 16-CTA cluster support; cleanly fall back to portable 8-CTA Cluster<2,4,1> if rejected.
    S.use_cluster16 = false;
#if !TPOW_FORCE_PORTABLE_CLUSTER
    if (cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeNonPortableClusterSizeAllowed, 1) == cudaSuccess &&
        cudaFuncSetAttribute(hidden<2, 8>, cudaFuncAttributeMaxDynamicSharedMemorySize, kSmem) == cudaSuccess) {
        cudaLaunchConfig_t probe_cfg{};
        probe_cfg.gridDim = kMainBlocks;
        probe_cfg.blockDim = 384;
        probe_cfg.dynamicSmemBytes = kSmem;
        cudaLaunchAttribute probe_attr{};
        probe_attr.id = cudaLaunchAttributeClusterDimension;
        probe_attr.val.clusterDim = {16, 1, 1};
        probe_cfg.attrs = &probe_attr;
        probe_cfg.numAttrs = 1;
        int num_clusters = 0;
        if (cudaOccupancyMaxActiveClusters(&num_clusters, hidden<2, 8>, &probe_cfg) == cudaSuccess &&
            num_clusters >= 7) {
            S.use_cluster16 = true;
        }
    }
    (void)cudaGetLastError();
#endif

    for (int i = 0; i < 2; ++i) {
        if (make_map(&S.main_x[i], S.act[i], kRows * 32, 96, 128)) return -1;
        if (make_map(&S.side_x[i], S.act[i], kRows * 32, 192, 128)) return -1;
    }
    for (int i = 0; i < 4; ++i) {
        if (make_map(&S.wmap[i], S.layers[i + 1].w, 4096 * 32, 256, 128)) return -1;
    }
    if (make_map(&S.head_x, S.act[0], kRows * 32, 64, 128)) return -1;
    if (make_map(&S.head_w, S.layers[5].w, 32, 32)) return -1;

    // Warm up kernels and initialize padding rows with a disposable seed.
    // If Cluster<2,8,1> fails at launch time, fall back seamlessly to portable Cluster<2,4,1>.
    uint8_t warm[32] = {0};
    SeedWords sw = tpow::seed_words(warm);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);
    if (make_model(sw, S.stream, false)) return -1;
    if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0 ||
        cudaStreamSynchronize(S.stream) != cudaSuccess ||
        cudaStreamSynchronize(S.d2h) != cudaSuccess) {
        if (!S.use_cluster16) return -1;
        (void)cudaGetLastError();
        S.use_cluster16 = false;
        if (compute_batch(sw, dmid, 0, 0, kBatchUnits, false) != 0) return -1;
        CK(cudaStreamSynchronize(S.stream));
        CK(cudaStreamSynchronize(S.d2h));
    }
    return 0;
}

extern "C" int tpow_run(const uint8_t seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    constexpr uint64_t limit = uint64_t(1) << 59;
    if (first_unit >= limit || n_units > limit - first_unit) return -1;
    if (!n_units) return 0;
    SeedWords sw = tpow::seed_words(seed);
    DigestMidstate dmid = tpow::make_digest_midstate(sw);

    if (make_model(sw, S.aux, true)) return -1;

    const uint64_t n_batches = (n_units + kBatchUnits - 1) / kBatchUnits;
    for (uint64_t b = 0; b <= n_batches; ++b) {
        if (b < n_batches) {
            uint64_t remaining = n_units - b * kBatchUnits;
            unsigned valid = remaining < kBatchUnits ? unsigned(remaining) : kBatchUnits;
            if (compute_batch(sw, dmid, first_unit + b * kBatchUnits, int(b & 1), valid, b == 0)) return -1;
            CK(cudaEventRecord(S.done[b & 1], S.d2h));
        }
        if (b > 0) {
            const uint64_t pb = b - 1;
            CK(cudaEventSynchronize(S.done[pb & 1]));
            uint64_t k = n_units - pb * kBatchUnits;
            if (k > kBatchUnits) k = kBatchUnits;
            if (emit(emit_ctx, S.hdig[pb & 1], k) != 0) return -1;
        }
    }
    return 0;
}

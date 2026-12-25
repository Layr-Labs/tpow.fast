// L0 producer of the opening with a second job for its matrix units.
//
// Warpgroups 0 and 1 make X1 with the arithmetic, the store addresses and the credits of
// embed_panel_v4_body<2, 0, 4, true>. They keep only half of the eight W0 panels in shared
// memory and load the other half once per turn, and X0 has six slots (two turns) in place
// of eight. That frees 80 KiB.
//
// Warpgroup 2 still hashes X0 and the deferred digests. In the time left it takes whole
// strips of its own through layers 0, 1 and 2, 64 rows at a time, with a ring of four
// 64-channel stages in the freed memory. Its layer 2 output goes to the ordinary places, so
// the closing half does not see a difference. The regular strips of the bundle get fewer.
//
// With "pair" set, the two cores of a pair share every weight load of their own strips. That
// halves the reads of the weights and ties the pace of the two together. tpow_init times both.
//
// Every PTX statement sits in hw, so the same source also runs on the CPU emulator that
// checks it (threads as fibers, random delays for every asynchronous operation).
#pragma once

namespace front_private {

using tpow_embed_v4::DeferredDigest;
using tpow_embed_v4::EmbedInput;
namespace emb = tpow_embed_v4::detail;

// Shared memory of one core.
constexpr unsigned kXSlots = 6u, kXSlot = 8192u;    // X0, 128 rows each, three per turn
constexpr unsigned kWSlots = 4u, kWSlot = 16384u;   // W0, 256 channels each, two per group of channels
constexpr unsigned kRing = 4u, kRingX = 4096u, kRingW = 16384u, kRingSlot = kRingX + kRingW;
constexpr unsigned kW0Off = kXSlots * kXSlot;
constexpr unsigned kRingOff = kW0Off + kWSlots * kWSlot;
constexpr unsigned kBarOff = kRingOff + kRing * kRingSlot;
constexpr unsigned kBiasOff = kBarOff + 256u;
constexpr unsigned kSyOff = kBiasOff + 8u * 1024u;
constexpr unsigned kOwnBiasOff = kSyOff + unsigned(tpow_embed_v4::kRunUnits) * 132u * 4u;
constexpr unsigned kPrgOff = kOwnBiasOff + 1024u;
constexpr unsigned kBytes = kPrgOff + 96u;
constexpr unsigned kXFull = kBarOff, kXFree = kXFull + 8u * kXSlots, kW0Ready = kXFree + 8u * kXSlots;
constexpr unsigned kRingReady = kW0Ready + 16u, kRingFree = kRingReady + 8u * kRing;
static_assert(kRingFree + 8u * kRing <= kBiasOff);
static_assert(kRingOff % 1024u == 0u && kRingX % 1024u == 0u && kOwnBiasOff % 16u == 0u);

// One item of own work is a tile. A block of 64 rows takes one input item, sixteen tiles of
// layer 1 and sixteen tiles of layer 2.
constexpr unsigned kOwnItems = 33u;
constexpr unsigned kOwnStages = 1024u;              // 16 tiles x 64 stages per layer
constexpr unsigned kOwnY1 = 262144u;                // Y1 behind X1 in the scratch memory of a core
constexpr unsigned kOwnScratch = 524288u;

#ifndef FP_HOST
namespace hw {
__device__ __forceinline__ uint8_t* smem() {
    extern __shared__ __align__(1024) uint8_t storage[];
    return storage;
}
__device__ __forceinline__ uint32_t shared_base(uint8_t* p) { return static_cast<uint32_t>(__cvta_generic_to_shared(p)); }
template<int Id, int N> __device__ __forceinline__ void sync() {
    asm volatile("barrier.sync %0, %1;" :: "n"(Id), "n"(N) : "memory");
}
__device__ __forceinline__ void cluster_sync() { asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory"); }
__device__ __forceinline__ void init_fence() { asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory"); }
__device__ __forceinline__ void shared_to_async() { asm volatile("fence.proxy.async.shared::cta;" ::: "memory"); }
__device__ __forceinline__ void global_to_async() {
    __threadfence();
    asm volatile("fence.proxy.async.global;" ::: "memory");
}
__device__ __forceinline__ void mbar_init(uint32_t bar, uint32_t count) {
    asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;" :: "r"(bar), "r"(count) : "memory");
}
__device__ __forceinline__ void mbar_expect(uint32_t bar, uint32_t bytes) {
    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;" :: "r"(bar), "r"(bytes) : "memory");
}
__device__ __forceinline__ void mbar_arrive(uint32_t bar) {
    asm volatile("mbarrier.arrive.shared::cta.b64 _, [%0];" :: "r"(bar) : "memory");
}
__device__ __forceinline__ void mbar_arrive_peer(uint32_t bar) {
    asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];" :: "r"(bar) : "memory");
}
__device__ __forceinline__ void mbar_wait(uint32_t bar, uint32_t parity) { tpow_schedule::wait_stage(bar, parity); }
// Has this phase completed? One answer for all N threads, without waiting for the phase.
template<int Id, int N> __device__ __forceinline__ bool mbar_done(uint32_t bar, uint32_t parity) {
    uint32_t v;
    asm volatile("{ .reg .pred p, q;\n"
                 "mbarrier.test_wait.parity.shared::cta.b64 p, [%1], %2;\n"
                 "bar.red.and.pred q, %3, %4, p;\n"
                 "selp.b32 %0, 1, 0, q; }"
                 : "=r"(v) : "r"(bar), "r"(parity), "n"(Id), "n"(N) : "memory");
    return v != 0u;
}
__device__ __forceinline__ uint32_t peer(uint32_t address, uint32_t rank) {
    uint32_t r;
    asm volatile("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(r) : "r"(address), "r"(rank));
    return r;
}
__device__ __forceinline__ void st_async(uint32_t to, const uint32_t* w, uint32_t bar) {
    asm volatile("st.async.shared::cluster.mbarrier::complete_tx::bytes.v4.u32 [%0], {%1,%2,%3,%4}, [%5];"
                 :: "r"(to), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "r"(bar) : "memory");
}
__device__ __forceinline__ void st_shared(uint8_t* p, const uint32_t* w) {
    *reinterpret_cast<uint4*>(p) = make_uint4(w[0], w[1], w[2], w[3]);
}
__device__ __forceinline__ uint64_t first_out() {
    uint64_t p; asm volatile("createpolicy.fractional.L2::evict_first.b64 %0, 1.0;" : "=l"(p)); return p;
}
__device__ __forceinline__ uint64_t normal_out() {
    uint64_t p; asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(p)); return p;
}
__device__ __forceinline__ uint64_t last_out() {
    uint64_t p; asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(p)); return p;
}
__device__ __forceinline__ void bulk(uint32_t to, const void* from, uint32_t bytes, uint32_t bar, uint64_t policy) {
    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes.L2::cache_hint [%0], [%1], %2, [%3], %4;"
                 :: "r"(to), "l"(from), "r"(bytes), "r"(bar), "l"(policy) : "memory");
}
// Half of a 32 KiB weight block, 64 input channels, from the paired copy of both layers. The second form puts the same
// bytes at the same place of both cores of the pair. Each core counts them on its own barrier.
__device__ __forceinline__ void w_half(uint32_t to, const CUtensorMap* map, const uint32_t (&at)[4], uint32_t bar, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.5d.shared::cta.global.tile.mbarrier::complete_tx::bytes.L2::cache_hint "
                 "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8;"
                 :: "r"(to), "l"(map), "r"(0u), "r"(at[0]), "r"(at[1]), "r"(at[2]), "r"(at[3]), "r"(bar), "l"(policy) : "memory");
}
__device__ __forceinline__ void w_half_both(uint32_t to, const CUtensorMap* map, const uint32_t (&at)[4], uint32_t bar, uint64_t policy) {
    asm volatile("cp.async.bulk.tensor.5d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3, %4, %5, %6}], [%7], %8, %9;"
                 :: "r"(to), "l"(map), "r"(0u), "r"(at[0]), "r"(at[1]), "r"(at[2]), "r"(at[3]), "r"(bar), "h"(uint16_t(3u)),
                    "l"(policy) : "memory");
}
__device__ __forceinline__ void w0_panel(uint32_t to, const CUtensorMap* map, unsigned channel, uint32_t bar) {
    emb::tma_load_cta(to, map, 0, int32_t(channel), bar, 0x14F0000000000000ULL);
}
__device__ __forceinline__ void w0_panel_both(uint32_t to, const CUtensorMap* map, unsigned channel, uint32_t bar) {
    asm volatile("cp.async.bulk.tensor.2d.shared::cluster.global.tile.mbarrier::complete_tx::bytes.multicast::cluster.L2::cache_hint "
                 "[%0], [%1, {%2, %3}], [%4], %5, %6;"
                 :: "r"(to), "l"(map), "r"(0), "r"(channel), "r"(bar), "h"(uint16_t(3u)), "l"(0x14F0000000000000ULL) : "memory");
}
__device__ __forceinline__ void st_global(int8_t* p, const uint32_t* w, uint64_t policy) {
    asm volatile("st.global.L1::no_allocate.L2::cache_hint.v4.u32 [%0], {%1,%2,%3,%4}, %5;"
                 :: "l"(p), "r"(w[0]), "r"(w[1]), "r"(w[2]), "r"(w[3]), "l"(policy) : "memory");
}
__device__ __forceinline__ uint32_t ld_acquire(const uint32_t* p) {
    uint32_t v; asm volatile("ld.acquire.gpu.global.u32 %0, [%1];" : "=r"(v) : "l"(p) : "memory"); return v;
}
__device__ __forceinline__ void st_release(uint32_t* p, uint32_t v) {
    asm volatile("st.release.gpu.global.u32 [%0], %1;" :: "l"(p), "r"(v) : "memory");
}
__device__ __forceinline__ void nap() { asm volatile("nanosleep.u32 256;" ::: "memory"); }
__device__ __forceinline__ uint64_t clock_ns() {
    uint64_t t; asm volatile("mov.u64 %0, %%globaltimer;" : "=l"(t)); return t;
}
__device__ __forceinline__ uint32_t same(uint32_t v) { return __shfl_sync(0xffffffffu, v, 0); }
// The compiler may not carry anything derived from this value into the next round of a loop.
__device__ __forceinline__ unsigned fresh(unsigned v) { asm volatile("" : "+r"(v)); return v; }
__device__ __forceinline__ void own_operands(uint32_t (&c)[128]) {
    #pragma unroll
    for (auto& v : c) cute::warpgroup_fence_operand(v);
}
__device__ __forceinline__ void undefined(uint32_t (&c)[128]) {
    #pragma unroll
    for (auto& v : c) asm volatile("" : "=r"(v));
}
__device__ __forceinline__ void arrive() { cute::warpgroup_arrive(); }
__device__ __forceinline__ void commit() { cute::warpgroup_commit_batch(); }
template<int Left> __device__ __forceinline__ void wait() { cute::warpgroup_wait<Left>(); }
__device__ __forceinline__ void mma_u8(uint64_t a, uint64_t b, uint32_t* c, bool add) {
    emb::mma_64x256x32(a, b, c, add, std::make_index_sequence<128>{});
}
__device__ __forceinline__ void mma_s8(uint64_t a, uint64_t b, uint32_t* c) {
    ::mma(a, b, c, true, std::make_index_sequence<128>{});
}
}  // namespace hw
#endif

// K-major operands with 64-byte rows and the 64 B swizzle.
constexpr uint64_t kRows64 = (2ull << 62) | (32ull << 32);
__device__ __forceinline__ uint32_t operand(uint32_t address) { return (address >> 4) | (1u << 16); }

// Channels 256 q .. 256 q + 255 of layer 0 belong to this core for q = panel(p, col).
__device__ __forceinline__ unsigned w0_channels(unsigned p, unsigned col) { return ((p >> 1) * 4u + 2u * col + (p & 1u)) * 256u; }
// Order of the bias words in shared memory. It fits the lanes of the accumulators.
__device__ __forceinline__ unsigned bias_from(unsigned j) { return (j & 240u) | ((j & 12u) >> 1) | ((j & 2u) << 2) | (j & 1u); }

// The hash state lives in shared memory, so that no register holds it during a tile.
__device__ __forceinline__ void save_prg(uint8_t* smem, const emb::FastPrgRegs& f) {
    const uint32_t v[6][4] = {{f.act[0], f.act[1], f.act[2], f.act[3]}, {f.act[4], f.act[5], f.act[6], f.act[7]},
                              {f.w10, f.w16, f.w17, f.c18}, {f.c19, f.c20, f.c21, f.c22}, {f.c23, f.c24, f.c25, f.c31},
                              {f.c32, f.blocks, uint32_t(f.first), uint32_t(f.first >> 32)}};
    #pragma unroll
    for (int i = 0; i < 6; ++i) hw::st_shared(smem + kPrgOff + 16 * i, v[i]);
}
__device__ __forceinline__ emb::FastPrgRegs load_prg(const uint8_t* smem) {
    const uint4* p = reinterpret_cast<const uint4*>(smem + kPrgOff);
    const uint4 a = p[0], b = p[1], c = p[2], d = p[3], e = p[4], g = p[5];
    emb::FastPrgRegs f;
    f.act[0] = a.x; f.act[1] = a.y; f.act[2] = a.z; f.act[3] = a.w;
    f.act[4] = b.x; f.act[5] = b.y; f.act[6] = b.z; f.act[7] = b.w;
    f.w10 = c.x; f.w16 = c.y; f.w17 = c.z; f.c18 = c.w;
    f.c19 = d.x; f.c20 = d.y; f.c21 = d.z; f.c22 = d.w;
    f.c23 = e.x; f.c24 = e.y; f.c25 = e.z; f.c31 = e.w;
    f.c32 = g.x; f.blocks = g.y; f.first = uint64_t(g.z) | (uint64_t(g.w) << 32);
    return f;
}
// 32 input bytes, as unsigned values for the U8 x S8 form.
__device__ __forceinline__ void input_words(const uint8_t* smem, unsigned local, uint32_t (&w)[8]) {
    const emb::FastPrgRegs f = load_prg(smem);
    #pragma unroll
    for (auto& v : w) v = 0u;
    if (local < f.blocks) emb::fast_prg_block(f, f.first + local, w);
    #pragma unroll
    for (auto& v : w) v ^= 0x80808080u;
}

// ---- warpgroups 0 and 1 -------------------------------------------------------------------

template<class Src>
__device__ __forceinline__ void make_x1(const CUtensorMap* tmap_w0, uint8_t* smem, uint32_t base, unsigned strips,
                                        uint32_t* produced, uint32_t* consumed, unsigned first, unsigned col) {
    using tpow_embed_v4::kQMul;
    const unsigned tid = threadIdx.x, wg = tid >> 7;
    const uint32_t peer_free = hw::peer(base + kXFree, col ^ 1u);
    hw::mbar_wait(base + kW0Ready, 0u);
    hw::mbar_wait(base + kW0Ready + 8u, 0u);
    // A turn is one strip: four groups of channels, three tiles of 128 rows each. Odd turns
    // take the groups in reverse, so the two groups left in shared memory come first.
    #pragma unroll 1
    for (unsigned serial = 0; serial < strips * 12u; ++serial) {
        const unsigned seq = serial / 3u, lane = serial - 3u * seq, turn = seq >> 2, chunk = seq & 3u;
        const unsigned group = chunk ^ ((turn & 1u) ? 3u : 0u), half = group & 1u;
        const unsigned slot = (turn & 1u) * 3u + lane;
        if (chunk == 0u) {
            hw::mbar_wait(base + kXFull + 8u * slot, (turn >> 1) & 1u);
            hw::shared_to_async();
        }
        if (chunk >= 2u && lane == 0u) hw::mbar_wait(base + kW0Ready + 8u * half, (turn + 1u) & 1u);
        const unsigned me = hw::fresh(tid);
        const unsigned r = (3u * first + lane) * 128u + (me >> 7) * 64u + ((me >> 5) & 3u) * 16u + ((me & 31u) >> 2), t = me & 3u;
        const uint32_t a = hw::same(operand(base + slot * kXSlot + wg * 4096u));
        uint32_t b = hw::same(operand(base + kW0Off + 2u * half * kWSlot));
        const uint32_t* bias = reinterpret_cast<const uint32_t*>(smem + kBiasOff) + group * 512u;
        int limit = 2;
        asm("" : "+r"(limit));
        #pragma unroll 1
        for (int p = 0; p < limit; ++p) {
            uint32_t c[128];
            hw::undefined(c);
            hw::own_operands(c);
            hw::arrive();
            hw::mma_u8(kRows64 | uint64_t(a), kRows64 | uint64_t(b), c, false);
            hw::mma_u8(kRows64 | uint64_t(a + 2u), kRows64 | uint64_t(b + 2u), c, true);
            hw::commit();
            b += kWSlot >> 4;
            // Each part of the ring needs 2 rows x 16 returns before it is written again.
            if (p == 0 && lane == 0u && seq >= 4u && (seq & 1u) == 0u) {
                if (tid == 0u) {
                    const uint32_t* credit = consumed + 2u * ((seq - 4u) >> 1) + first;
                    while (hw::ld_acquire(credit) != 32u) hw::nap();
                }
                hw::sync<5, 256>();
            }
            hw::wait<0>();
            hw::own_operands(c);
            int8_t* const to = Src::x1(r / 192u, 4u * chunk + 2u * col + unsigned(p)) + (r / 64u % 3u) * 24576u + wire::xvec<64>(r & 63u, t);
            #pragma unroll
            for (unsigned g = 0; g < 4u; ++g) {
                uint32_t o0[4], o1[4];
                #pragma unroll
                for (unsigned j = 0; j < 4u; ++j) {
                    const uint4 z = reinterpret_cast<const uint4*>(bias + g * 64u)[j * 4u + t];
                    const unsigned i = g * 32u + j * 8u;
                    o0[j] = emb::pack_top(c[i + 0] * kQMul + z.y, c[i + 1] * kQMul + z.x, c[i + 4] * kQMul + z.w, c[i + 5] * kQMul + z.z);
                    o1[j] = emb::pack_top(c[i + 2] * kQMul + z.y, c[i + 3] * kQMul + z.x, c[i + 6] * kQMul + z.w, c[i + 7] * kQMul + z.z);
                }
                int8_t* const q = to + (g >> 1) * 1048576u + (g & 1u) * 12288u;
                hw::st_global(q, o0, hw::first_out());
                hw::st_global(q + 512, o1, hw::first_out());
            }
            bias += 256;
        }
        if (lane == 2u || chunk == 3u) {
            hw::sync<4, 256>();
            if (tid == 0u) {
                // The second core owns the first two steps on odd turns.
                if (lane == 2u) hw::st_release(produced + 2u * (2u * seq + (col ^ (turn & 1u))) + first, 1u);
                if (lane == 2u && chunk < 2u) {
                    // This group is not needed again before the one two places further on.
                    const uint32_t bar = base + kW0Ready + 8u * half;
                    hw::mbar_expect(bar, 2u * kWSlot);
                    hw::w0_panel(base + kW0Off + 2u * half * kWSlot, tmap_w0, w0_channels(2u * (group ^ 2u), col), bar);
                    hw::w0_panel(base + kW0Off + (2u * half + 1u) * kWSlot, tmap_w0, w0_channels(2u * (group ^ 2u) + 1u, col), bar);
                }
                if (chunk == 3u) {
                    hw::mbar_arrive(base + kXFree + 8u * slot);
                    hw::mbar_arrive_peer(peer_free + 8u * slot);
                }
            }
        }
    }
}

// ---- own strips on warpgroup 2 ------------------------------------------------------------

// Thread 256 only. Stage n of a layer: tile n / 64, input channels 64 (n % 64) onwards.
//
// The weights come from the paired copy that the regular blocks read. The other copy is a plain array, and reading it
// here as well would put both layers into the L2 cache a second time, 32 MiB on top of the 32 MiB in use.
// Layer 2 lives in the half of the first pair, layer 1 in the half of the second one. Each pair asks the cache to keep
// the near weights only. The far ones pass through.
template<class Src>
__device__ __forceinline__ void own_load(const CUtensorMap* w_map, uint32_t base, unsigned core, bool pair, unsigned layer2, unsigned n) {
    const unsigned k = n & 3u, tile = n >> 6, t = n & 63u;
    const uint32_t slot = base + kRingOff + k * kRingSlot, bar = base + kRingReady + 8u * k;
    const bool bias = t == 8u;  // the tile before this one has used its bias by now
    hw::mbar_expect(bar, kRingSlot + (bias ? 1024u : 0u));
    hw::bulk(slot, Src::scratch(core) + layer2 * kOwnY1 + t * 4096u, kRingX, bar, hw::normal_out());
    if (bias) hw::bulk(base + kOwnBiasOff, Src::b(layer2) + tile * 256u, 1024u, bar, hw::last_out());
    const unsigned panel = t >> 1, home = ((Src::phase() >> (panel >> 1)) ^ (0x6996u >> tile) ^ layer2) & 1u;
    const uint32_t at[4] = {((tile & 1u) << 6) | (home << 5), tile & 2u, (tile & 4u) >> 1, (panel << 2) | ((tile & 8u) >> 2) | (t & 1u)};
    const uint64_t keep = (core >> 1) != layer2 ? hw::last_out() : hw::first_out();
    if (pair) {
        if ((k & 1u) == (core & 1u)) {
            hw::mbar_wait(base + kRingFree + 8u * k, ((n >> 2) & 1u) ^ 1u);
            hw::w_half_both(slot + kRingX, w_map, at, bar, keep);
        }
    } else {
        hw::w_half(slot + kRingX, w_map, at, bar, keep);
    }
}
// Thread 256 only. Panel n of W0 for the rows of this core.
__device__ __forceinline__ void own_load_w0(const CUtensorMap* tmap_w0, uint32_t base, unsigned core, bool pair, unsigned n, bool used) {
    const unsigned k = n & 3u;
    const uint32_t to = base + kRingOff + k * kRingSlot + kRingX, bar = base + kRingReady + 8u * k;
    hw::mbar_expect(bar, kRingW);
    if (pair) {
        if ((k & 1u) == (core & 1u)) {
            if (used) hw::mbar_wait(base + kRingFree + 8u * k, ((n >> 2) & 1u) ^ 1u);
            hw::w0_panel_both(to, tmap_w0, n * 256u, bar);
        }
    } else {
        hw::w0_panel(to, tmap_w0, n * 256u, bar);
    }
}
// Thread 256 only. This core has read stage n. Slot k belongs to core k % 2 of the pair.
__device__ __forceinline__ void own_free(uint32_t base, unsigned core, bool pair, unsigned n) {
    if (pair) {
        const unsigned k = n & 3u, col = core & 1u;
        const uint32_t bar = base + kRingFree + 8u * k;
        if ((k & 1u) == col) hw::mbar_arrive(bar);
        else hw::mbar_arrive_peer(hw::peer(bar, col ^ 1u));
    }
}

// Input rows and layer 0 for one block of 64 rows.
template<class Src>
__device__ __forceinline__ void own_input(const CUtensorMap* tmap_w0, const uint32_t* __restrict__ b0, uint8_t* smem, uint32_t base,
                                          unsigned core, bool pair, unsigned q, unsigned first_row, bool used) {
    using tpow_embed_v4::kQMul;
    const unsigned t = q & 3u, r = (q >> 5) * 16u + ((q & 31u) >> 2);
    {
        uint32_t w[8];
        input_words(smem, first_row * 2u + q, w);
        const unsigned off = q * 32u, to = kRingOff + (off ^ ((off >> 3) & 48u));
        hw::st_shared(smem + to, w);
        hw::st_shared(smem + (to ^ 16u), w + 4);
    }
    hw::shared_to_async();
    hw::sync<7, 128>();
    if (q == 0u) {
        #pragma unroll 1
        for (unsigned n = 0; n < kRing; ++n) own_load_w0(tmap_w0, base, core, pair, n, used);
    }
    uint32_t* const bias = reinterpret_cast<uint32_t*>(smem + kOwnBiasOff);
    const uint32_t a = operand(base + kRingOff);
    #pragma unroll 1
    for (unsigned n = 0; n < 16u; ++n) {
        const unsigned k = n & 3u;
        #pragma unroll
        for (unsigned j = q; j < 256u; j += 128u) bias[j ^ 1u] = b0[n * 256u + bias_from(j)];
        const uint32_t b = operand(base + kRingOff + k * kRingSlot + kRingX);
        hw::mbar_wait(base + kRingReady + 8u * k, (n >> 2) & 1u);
        uint32_t c[128];
        hw::undefined(c);
        hw::own_operands(c);
        hw::arrive();
        hw::mma_u8(kRows64 | uint64_t(a), kRows64 | uint64_t(b), c, false);
        hw::mma_u8(kRows64 | uint64_t(a + 2u), kRows64 | uint64_t(b + 2u), c, true);
        hw::commit();
        hw::wait<0>();
        hw::own_operands(c);
        hw::sync<7, 128>();
        if (q == 0u) {
            own_free(base, core, pair, n);
            if (n + kRing < 16u) own_load_w0(tmap_w0, base, core, pair, n + kRing, true);
        }
        int8_t* const to = Src::scratch(core) + n * 16384u + wire::xvec<64>(r, t);
        #pragma unroll
        for (unsigned g = 0; g < 4u; ++g) {
            uint32_t o0[4], o1[4];
            #pragma unroll
            for (unsigned j = 0; j < 4u; ++j) {
                const uint4 z = reinterpret_cast<const uint4*>(bias + g * 64u)[j * 4u + t];
                const unsigned i = g * 32u + j * 8u;
                o0[j] = emb::pack_top(c[i + 0] * kQMul + z.y, c[i + 1] * kQMul + z.x, c[i + 4] * kQMul + z.w, c[i + 5] * kQMul + z.z);
                o1[j] = emb::pack_top(c[i + 2] * kQMul + z.y, c[i + 3] * kQMul + z.x, c[i + 6] * kQMul + z.w, c[i + 7] * kQMul + z.z);
            }
            hw::st_global(to + g * 4096u, o0, hw::normal_out());
            hw::st_global(to + g * 4096u + 512u, o1, hw::normal_out());
        }
        hw::sync<7, 128>();
    }
}

// 64 rows x 256 channels of layer 1 or 2.
template<class Src>
__device__ __forceinline__ void own_tile(const CUtensorMap* w_map, uint8_t* smem, uint32_t base, unsigned core, bool pair, unsigned q, unsigned strip, unsigned block,
                                         unsigned layer2, unsigned tile) {
    if (tile == 0u) {
        // The input of this layer comes from ordinary stores of these threads.
        hw::global_to_async();
        hw::sync<7, 128>();
        if (q == 0u) {
            #pragma unroll 1
            for (unsigned n = 0; n < kRing; ++n) own_load<Src>(w_map, base, core, pair, layer2, n);
        }
    }
    uint32_t c[128];
    #pragma unroll
    for (auto& v : c) v = kOffset;
    const uint32_t low = operand(base + kRingOff);
    constexpr uint64_t high = wire::descriptor_high<32>();
    #pragma unroll 1
    for (unsigned t = 0; t < 64u; ++t) {
        const unsigned k = t & 3u;
        hw::mbar_wait(base + kRingReady + 8u * k, (t >> 2) & 1u);
        const uint32_t a = low + k * (kRingSlot >> 4), b = a + (kRingX >> 4);
        hw::own_operands(c);
        hw::arrive();
        hw::mma_s8(kRows64 | uint64_t(a), high | uint64_t(b), c);
        hw::mma_s8(kRows64 | uint64_t(a + 2u), high | uint64_t(b + 512u), c);
        hw::commit();
        if (t != 0u) {
            // Stage t - 1 has left the matrix unit. Its slot takes the stage four places on.
            hw::wait<1>();
            hw::sync<7, 128>();
            const unsigned n = tile * 64u + t - 1u;
            if (q == 0u) {
                own_free(base, core, pair, n);
                if (n + kRing < kOwnStages) own_load<Src>(w_map, base, core, pair, layer2, n + kRing);
            }
        }
    }
    hw::wait<0>();
    hw::own_operands(c);
    hw::sync<7, 128>();
    if (q == 0u) {
        const unsigned n = tile * 64u + 63u;
        own_free(base, core, pair, n);
        if (n + kRing < kOwnStages) own_load<Src>(w_map, base, core, pair, layer2, n + kRing);
    }
    q = hw::fresh(q);
    const unsigned lane = q & 3u, r = (q >> 5) * 16u + ((q & 31u) >> 2);
    int8_t* const to = (layer2 ? Src::y2(strip, core, tile, block) : Src::scratch(core) + kOwnY1 + tile * 16384u) + wire::xvec<64>(r, lane);
    const unsigned odd = layer2 ? unsigned(kHomeStride) : 4096u, high_half = layer2 ? 16384u : 8192u;
    const uint32_t* const bias = reinterpret_cast<const uint32_t*>(smem + kOwnBiasOff);
    #pragma unroll
    for (unsigned g = 0; g < 4u; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (unsigned j = 0; j < 8u; ++j) {
            const uint2 z = *reinterpret_cast<const uint2*>(bias + g * 64u + j * 8u + lane * 2u);
            const uint32_t b0 = TPOW_RF_BANK_SWAP ? z.y : z.x, b1 = TPOW_RF_BANK_SWAP ? z.x : z.y;
            #pragma unroll
            for (unsigned i = 0; i < 2u; ++i) {
                const unsigned e = g * 32u + j * 4u + i * 2u;
                v[i][j * 2u] = c[e] * tpow::Q_MUL + b0;
                v[i][j * 2u + 1u] = c[e + 1u] * tpow::Q_MUL + b1;
            }
        }
        #pragma unroll
        for (unsigned i = 0; i < 2u; ++i) {
            const uint32_t* p = v[i];
            const uint32_t o[4] = {emb::pack_top(p[0], p[1], p[2], p[3]), emb::pack_top(p[4], p[5], p[6], p[7]),
                                   emb::pack_top(p[8], p[9], p[10], p[11]), emb::pack_top(p[12], p[13], p[14], p[15])};
            hw::st_global(to + ((g & 1u) * odd + (g >> 1) * high_half + i * 512u), o, hw::normal_out());
        }
    }
    // Not needed for the bias: the next tile asks for its bias behind the barrier of its own stages.
    hw::sync<7, 128>();
}

// ---- warpgroup 2 --------------------------------------------------------------------------

template<class Src>
__device__ __forceinline__ void hash_and_own(const CUtensorMap* tmap_w0, const CUtensorMap* w_map, const uint32_t* __restrict__ b0, uint8_t* smem, uint32_t base,
                                             unsigned strips, unsigned first, unsigned col, DeferredDigest& prev, unsigned phases,
                                             unsigned own_first, unsigned own_strips, bool pair) {
    const unsigned core = 2u * first + col;
    const unsigned steps = 3u * strips, blocks = 3u * own_strips;
    static_assert(uint64_t(3u * kPipeMaxSteps) * (3u * kPipeMaxSteps) < (1ull << 32));
    unsigned step = 0u, phase = 0u, block = 0u, item = 0u;
    #pragma unroll 1
    for (;;) {
        const unsigned q = hw::fresh(threadIdx.x) - 256u;
        // The input of the next turn comes first. Its slots are free once both cores have read them.
        const unsigned round = step / kXSlots, slot = step - kXSlots * round;
        if (step < steps && (round == 0u || hw::mbar_done<9, 128>(base + kXFree + 8u * slot, (round & 1u) ^ 1u))) {
            const unsigned turn = step / 3u, row = (turn * 6u + first * 3u + (step - 3u * turn)) * 128u;
            const unsigned half = q + col * 128u, off = half * 32u, sw = off ^ ((off >> 3) & 48u);
            uint32_t w[8];
            input_words(smem, row * 2u + half, w);
            const unsigned to = slot * kXSlot + sw;
            hw::st_shared(smem + to, w);
            hw::st_shared(smem + (to ^ 16u), w + 4);
            const uint32_t there = hw::peer(base + slot * kXSlot + sw, col ^ 1u), bar = hw::peer(base + kXFull + 8u * slot, col ^ 1u);
            hw::st_async(there, w, bar);
            hw::st_async(there ^ 16u, w + 4, bar);
            hw::shared_to_async();
            hw::sync<3, 128>();
            if (q == 0u) hw::mbar_expect(base + kXFull + 8u * slot, 4096u);
            ++step;
            continue;
        }
        // There are more digest phases than steps, because the bundle before had the own strips, too.
        // Spread them evenly, so that none is left when the regular strips end.
        if (phase < phases && (phase * steps < step * phases || step == steps)) {
            const unsigned part = phase % unsigned(tpow_embed_v4::kRunPeriod), run = phase / unsigned(tpow_embed_v4::kRunPeriod);
            // The hash of the run before this one still reads the rows this one writes.
            if (part == 0u) hw::sync<3, 128>();
            tpow_embed_v4::reduce_digest(prev, run * 4u + core, part, reinterpret_cast<uint32_t (*)[132]>(smem + kSyOff), q);
            ++phase;
            continue;
        }
        if (block < blocks) {
            const unsigned strip = own_first + block / 3u, part = block % 3u;
            if (block == 0u && item == 0u && q == 0u) Src::stamp(core, 1u);
            if (item == 0u)
                own_input<Src>(tmap_w0, b0, smem, base, core, pair, q, strip * 768u + core * 192u + part * 64u, block != 0u);
            else
                own_tile<Src>(w_map, smem, base, core, pair, q, strip, part, unsigned(item > 16u), (item - 1u) & 15u);
            if (++item == kOwnItems) {
                item = 0u;
                if (++block == blocks && q == 0u) Src::stamp(core, 2u);
            }
            continue;
        }
        if (step == steps) break;
        hw::mbar_wait(base + kXFree + 8u * slot, (round & 1u) ^ 1u);
    }
}

// The producer of rows 384 first .. 384 first + 383. Two cores, 384 threads each.
template<class Src>
__device__ __forceinline__ void producer_body(const EmbedInput* __restrict__ input, const CUtensorMap* tmap_w0, const CUtensorMap* w_map,
                                              const uint32_t* __restrict__ b0,
                                              unsigned strips, uint32_t* produced, uint32_t* consumed, unsigned first, DeferredDigest prev,
                                              unsigned phases, unsigned own_first, unsigned own_strips, bool pair) {
    uint8_t* const smem = hw::smem();
    const uint32_t base = hw::shared_base(smem);
    const unsigned tid = threadIdx.x, col = blockIdx.x & 1u;
    uint32_t* const bias = reinterpret_cast<uint32_t*>(smem + kBiasOff);
    for (unsigned j = tid; j < 2048u; j += 384u) bias[j ^ 1u] = b0[w0_channels(j >> 8, col) + bias_from(j & 255u)];
    if (tid == 0u) {
        #pragma unroll 1
        for (unsigned s = 0; s < kXSlots; ++s) {
            hw::mbar_init(base + kXFull + 8u * s, 1u);
            hw::mbar_init(base + kXFree + 8u * s, 2u);
        }
        #pragma unroll 1
        for (unsigned s = 0; s < 2u; ++s) hw::mbar_init(base + kW0Ready + 8u * s, 1u);
        #pragma unroll 1
        for (unsigned s = 0; s < kRing; ++s) {
            hw::mbar_init(base + kRingReady + 8u * s, 1u);
            hw::mbar_init(base + kRingFree + 8u * s, 2u);
        }
        save_prg(smem, emb::make_fast_prg(*input));
        hw::shared_to_async();
        #pragma unroll 1
        for (unsigned s = 0; s < 2u; ++s) {
            const uint32_t bar = base + kW0Ready + 8u * s;
            hw::mbar_expect(bar, 2u * kWSlot);
            hw::w0_panel(base + kW0Off + 2u * s * kWSlot, tmap_w0, w0_channels(2u * s, col), bar);
            hw::w0_panel(base + kW0Off + (2u * s + 1u) * kWSlot, tmap_w0, w0_channels(2u * s + 1u, col), bar);
        }
        Src::stamp(2u * first + col, 0u);
    }
    hw::init_fence();
    hw::cluster_sync();
    if (tid >= 256u) {
        hash_and_own<Src>(tmap_w0, w_map, b0, smem, base, strips, first, col, prev, prev.input ? phases : 0u, own_first, own_strips, pair);
    } else {
        make_x1<Src>(tmap_w0, smem, base, strips, produced, consumed, first, col);
        if (tid == 0u) Src::stamp(2u * first + col, 3u);
    }
    hw::cluster_sync();
}

}  // namespace front_private

#pragma once

// A visit covers 128 rows and either 416 or 384 columns. The first and
// last 48 K32 planes use mirror-image slots, retaining X across a turn.
constexpr unsigned kWideSmem = kSmem;
static_assert(kWideSmem == 231488);
constexpr unsigned kWideStages = 48;
constexpr unsigned kWideCarry = 20;
static_assert(kWideStages % 4 == 0 && kWideStages == 2 * kWideCarry + 8);

// Packed bytes from low to high: K32 start, plane count, X KiB, W KiB.
// Adjacent stages have disjoint X and W regions for one-stage lookahead.
// W needs at most 13 KiB per plane. X occupies 4 KiB per plane.
__device__ __constant__ unsigned wide_steps[kWideStages] = {
    0xd3bc0100u, 0xc0b80101u, 0xd3b40102u, 0xb8b00103u,
    0xd3ac0104u, 0xb0a80105u, 0xc6a00206u, 0xa8980208u,
    0xc690020au, 0x9888020cu, 0xc680020eu, 0x88780210u,
    0xc6700212u, 0x78600414u, 0xac500418u, 0x6040041cu,
    0xac300420u, 0x40200424u, 0xac100428u, 0x2000042cu,
    0xac100430u, 0x78000434u, 0xac100438u, 0x7800043cu,
    0x20100440u, 0xac000444u, 0x78200448u, 0xac10044cu,
    0x20000450u, 0xac100454u, 0x40200458u, 0xac30045cu,
    0x60400460u, 0xac500464u, 0x78600468u, 0xc670026cu,
    0x8878026eu, 0xc6800270u, 0x98880272u, 0xc6900274u,
    0xa8980276u, 0xc6a00278u, 0xb0a8017au, 0xd3ac017bu,
    0xb8b0017cu, 0xd3b4017du, 0xc0b8017eu, 0xd3bc017fu,
};

__device__ __forceinline__ void wide_wait_empty(unsigned bar, unsigned phase) {
    // The sender reacquires shared storage for the next asynchronous copy.
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.relaxed.cluster.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; "
                 "fence.acquire.sync_restrict::shared::cluster.cluster; "
                 "fence.proxy.async::generic.acquire.sync_restrict::shared::cluster.cluster; }" :: "r"(bar), "r"(phase) : "memory");
}

template<size_t... I>
__device__ __forceinline__ void wide_mma(uint4 a, uint64_t b, uint32_t* c, bool add,
                                         std::index_sequence<I...>) {
    using namespace cute::SM90::GMMA;
    const auto scale = add ? ScaleOut::One : ScaleOut::Zero;
    if constexpr (sizeof...(I) == 112)
        MMA_64x224x32_S32S8S8_RS_TN_SATURATE::fma(a.x, a.y, a.z, a.w, b, c[I]..., scale);
    else if constexpr (sizeof...(I) == 96)
        MMA_64x192x32_S32S8S8_RS_TN_SATURATE::fma(a.x, a.y, a.z, a.w, b, c[I]..., scale);
    else {
        static_assert(sizeof...(I) == 16);
        MMA_64x32x32_S32S8S8_RS_TN_SATURATE::fma(a.x, a.y, a.z, a.w, b, c[I]..., scale);
    }
}

__device__ __forceinline__ void wide_keep(uint4& z) {
    cute::warpgroup_fence_operand(z.x);
    cute::warpgroup_fence_operand(z.y);
    cute::warpgroup_fence_operand(z.z);
    cute::warpgroup_fence_operand(z.w);
}

template<int M, int N, bool HEAD>
__global__ void __launch_bounds__(256) __cluster_dims__(M * N, 1, 1)
widecarry(const int8_t* __restrict__ x, const int8_t* __restrict__ w,
          const uint32_t* __restrict__ bias, int8_t* __restrict__ y,
          const uint2* __restrict__ w5p, uint32_t* __restrict__ part) {
    static_assert((M == 8 && N == 2) || (M == 4 && N == 2) || (M == 2 && N == 1));
    extern __shared__ __align__(1024) unsigned char storage[];
    const unsigned base = __cvta_generic_to_shared(storage);
    const unsigned ready = base + 224 * 1024, empty = ready + 16;
    const unsigned hbar = base + kHeadBarOffset;
    const unsigned tid = threadIdx.x;
    const auto* cached = reinterpret_cast<const uint32_t*>(storage + kBiasOffset);
    if (tid == 0) {
        #pragma unroll
        for (int s = 0; s < 2; ++s) {
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(ready + s * 8));
            asm volatile("mbarrier.init.shared::cta.b64 [%0], %1;"
                         :: "r"(empty + s * 8), "r"(M + N - 1));
        }
        if constexpr (HEAD)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1;" :: "r"(hbar));
        asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
    }
    asm volatile("fence.mbarrier_init.release.cluster;" ::: "memory");
    asm volatile("barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");

    unsigned elected;
    asm volatile("{ .reg .pred p; elect.sync _|p, 0xffffffff; selp.b32 %0, 1, 0, p; }" : "=r"(elected));
    const unsigned release = map_peer(empty, tid % (M * N));
    const unsigned r = blockIdx.x % M, c = blockIdx.x / M % N, wg = tid / 128;
    constexpr uint16_t rowMask = ((1u << (M * N)) - 1) / ((1u << M) - 1);
    const unsigned wmask = ((1u << M) - 1) << (M * c);
    // SW32, K major. Descriptors use the CTA-local start in 16-byte units.
    constexpr uint64_t hi = (3ull << 62) | (16ull << 32) | (1ull << 16);
    const unsigned origin = (base & 0x3ffffu) >> 4;
    constexpr unsigned passes = 10 / N;
    #pragma unroll 1
    for (unsigned it = 0; it < 120; ++it) {
        const unsigned row = M == 8 ? 56 * (it / passes) + 8 * (blockIdx.x / 16) + r :
                             M == 4 ? 1344 + 4 * (it / passes) + r :
                                      1440 + 12 * (it / passes) + blockIdx.x;
        const unsigned pass = it % passes, panel = pass * N + c;
        const unsigned col = panel * 416 - (panel == 9 ? 32 : 0);
        auto body = [&](auto width) {
            constexpr int n = decltype(width)::value;
            auto issue = [&](unsigned t) {
                if (tid < 32 && elected && t < kWideStages) {
                    const unsigned s = t & 1, bar = ready + 8 * s;
                    const unsigned entry = wide_steps[t];
                    const unsigned j = entry & 255, k = (entry >> 8) & 255;
                    const unsigned xs = (entry >> 16) & 255, ws = entry >> 24;
                    const unsigned q = (pass & 1) ? 128 - j - k : j;
                    const bool take = !pass || t >= kWideCarry;
                    if (t >= 2) wide_wait_empty(empty + 8 * s, 1 ^ ((t / 2) & 1));
                    const unsigned bytes = take * k * 4096 + n * k * 32 + (t == 2 ? 4 * n : 0);
                    asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                                 :: "r"(bar), "r"(bytes) : "memory");
                    if (t == 2)
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                     "[%0], [%1], %3, [%2];"
                                     :: "r"(base + kBiasOffset), "l"(bias + col), "r"(bar), "n"(4 * n) : "memory");
                    if (take) {
                        const unsigned count = k * 4096 / N, add = c * count;
                        const unsigned dx = base + 1024 * xs + add;
                        const auto* px = x + (row * 128 + q) * 4096 + add;
                        uint64_t policy;
                        asm volatile("createpolicy.fractional.L2::evict_normal.b64 %0, 1.0;" : "=l"(policy));
                        if constexpr (N == 2)
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes."
                                         "multicast::cluster.L2::cache_hint [%0], [%1], %5, [%2], %3, %4;"
                                         :: "r"(dx), "l"(px), "r"(bar), "h"(uint16_t(rowMask << r)),
                                            "l"(policy), "r"(count) : "memory");
                        else
                            asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes."
                                         "L2::cache_hint [%0], [%1], %3, [%2], %4;"
                                         :: "r"(dx), "l"(px), "r"(bar), "r"(count), "l"(policy) : "memory");
                    }
                    const unsigned count = n * 32 * k / M, add = r * count;
                    const auto* pw = w + col * 4096 + q * n * 32 + add;
                    const unsigned dw = base + ws * 1024 + add;
                    uint64_t policy;
                    asm volatile("createpolicy.fractional.L2::evict_last.b64 %0, 1.0;" : "=l"(policy));
                    asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes."
                                 "multicast::cluster.L2::cache_hint [%0], [%1], %5, [%2], %3, %4;"
                                 :: "r"(dw), "l"(pw), "r"(bar), "h"(uint16_t(wmask)),
                                    "l"(policy), "r"(count) : "memory");
                }
            };

            issue(0);
            uint32_t acc[n / 2];
            #pragma unroll
            for (auto& a : acc) asm volatile("mov.b32 %0, %1;" : "=r"(a) : "n"(kOffset));
            #pragma unroll 1
            for (unsigned t = 0; t < kWideStages; ++t) {
                const unsigned s = t & 1;
                issue(t + 1);
                // The penultimate CTA join retires the old W slice at 192 KiB.
                if constexpr (HEAD) {
                    if (t + 1 == kWideStages && tid == 0) {
                        asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                                     :: "r"(hbar), "n"(32 * n) : "memory");
                        asm volatile("cp.async.bulk.shared::cluster.global.mbarrier::complete_tx::bytes "
                                     "[%0], [%1], %3, [%2];"
                                     :: "r"(base + 192 * 1024), "l"((const char*)w5p + col * 32),
                                        "r"(hbar), "n"(32 * n) : "memory");
                    }
                }
                wait_stage(ready + 8 * s, (t / 2) & 1);
                const unsigned entry = wide_steps[t];
                const unsigned k = (entry >> 8) & 255;
                const unsigned xs = (entry >> 16) & 255, ws = entry >> 24;
                const unsigned bw = origin + 64 * ws;
                auto compute = [&](auto grain) {
                    constexpr unsigned count = decltype(grain)::value;
                    uint4 v[count];
                    #pragma unroll
                    for (unsigned j = 0; j < count; ++j)
                        asm volatile("ld.shared.v4.u32 {%0,%1,%2,%3}, [%4];"
                                     : "=r"(v[j].x), "=r"(v[j].y), "=r"(v[j].z), "=r"(v[j].w)
                                     : "r"(base + 16 * tid + 1024 * xs + 4096 * j) : "memory");
                    #pragma unroll
                    for (auto& a : acc) cute::warpgroup_fence_operand(a);
                    cute::warpgroup_arrive();
                    #pragma unroll
                    for (unsigned j = 0; j < count; ++j) {
                        const unsigned h = bw + j * 2 * n;
                        wide_mma(v[j], hi | h, acc, true, std::make_index_sequence<(n - 192) / 2>{});
                        wide_mma(v[j], hi | (h + 2 * (n - 192)), acc + (n - 192) / 2, true,
                                 std::make_index_sequence<96>{});
                    }
                    cute::warpgroup_commit_batch();
                    cute::warpgroup_wait<0>();
                    #pragma unroll
                    for (auto& z : v) wide_keep(z);
                    #pragma unroll
                    for (auto& a : acc) cute::warpgroup_fence_operand(a);
                };
                if (k == 4) compute(std::integral_constant<unsigned, 4>{});
                else if (k == 2) compute(std::integral_constant<unsigned, 2>{});
                else compute(std::integral_constant<unsigned, 1>{});

                // All generic X reads and all tensor work must retire before
                // any row or column peer can start a same-slot overwrite.
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                // WG1 can proceed while WG0 posts releases. Re-entering gate
                // 6+s needs W(t+2), whose senders have seen this gate retire.
                // At the last stage both groups must finish before slab reuse.
                asm volatile("{ .reg .pred advance; setp.eq.u32 advance, %0, 1; "
                             "@advance barrier.arrive %1, 256; "
                             "@!advance barrier.sync %1, 256; }"
                             :: "r"(unsigned(wg && t + 1 < kWideStages)), "r"(6 + s) : "memory");
                // Only CTA-local shared reads need publication to the cluster.
                if (tid < M * N && (tid % M == r || tid / M == c))
                    asm volatile("fence.release.sync_restrict::shared::cta.cluster; "
                                 "mbarrier.arrive.relaxed.cluster.shared::cluster.b64 _, [%0];"
                                 :: "r"(release + 8 * s) : "memory");
            }

            // On the next turn, X-only peers can release before seeing a new
            // multicast. Consume both terminal phases before the cluster join.
            if (tid < 32 && elected) {
                wide_wait_empty(empty, 1);
                wide_wait_empty(empty + 8, 1);
            }
            [[maybe_unused]] uint4 ap[n / 32];
            #pragma unroll
            for (int k = 0; k < n / 32; ++k) {
                unsigned v[2][8];
                #pragma unroll
                for (int j = 0; j < 4; ++j) {
                    const uint2 b = *reinterpret_cast<const uint2*>(cached + 32 * k + 8 * j + 2 * (tid & 3));
                    #pragma unroll
                    for (int i = 0; i < 2; ++i) {
                        const int a = k * 16 + j * 4 + i * 2;
                        v[i][2 * j] = acc[a] * tpow::Q_MUL + b.x;
                        v[i][2 * j + 1] = acc[a + 1] * tpow::Q_MUL + b.y;
                    }
                }
                uint4 z = make_uint4(pack_top(v[0][0], v[0][1], v[0][2], v[0][3]),
                                     pack_top(v[1][0], v[1][1], v[1][2], v[1][3]),
                                     pack_top(v[0][4], v[0][5], v[0][6], v[0][7]),
                                     pack_top(v[1][4], v[1][5], v[1][6], v[1][7]));
                if constexpr (HEAD) ap[k] = z;
                else asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                                  :: "l"(y + row * 524288 + 128 * col + 4096 * k + 16 * tid),
                                     "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
            }
            if constexpr (HEAD) {
                wait_stage(hbar, it & 1);
                uint32_t h[16]{};
                cute::warpgroup_arrive();
                #pragma unroll
                for (int k = 0; k < n / 32; ++k) {
                    wide_mma(ap[k], hi | (origin + 64 * 192 + 64 * k), h, k > 0,
                             std::make_index_sequence<16>{});
                    if (k == 7 || k + 1 == n / 32) cute::warpgroup_commit_batch();
                }
                cute::warpgroup_wait<0>();
                #pragma unroll
                for (auto& a : h) cute::warpgroup_fence_operand(a);
                #pragma unroll
                for (auto& z : ap) wide_keep(z);

                // The last CTA join has retired W at the top of the arena.
                const unsigned slab = base + 208 * 1024 + tid / 32 * 2048;
                #pragma unroll
                for (int k = 0; k < 4; ++k)
                    asm volatile("st.shared.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "r"(slab + (32 * k + tid % 32) * 16), "r"(h[4 * k]),
                                    "r"(h[4 * k + 1]), "r"(h[4 * k + 2]), "r"(h[4 * k + 3]) : "memory");
                asm volatile("fence.proxy.async.shared::cta;" ::: "memory");
                asm volatile("barrier.sync %0, 128;" :: "r"(wg + 1) : "memory");
                if (!(tid & 127))
                    asm volatile("cp.reduce.async.bulk.global.shared::cta.bulk_group.add.u32 [%0], [%1], 8192;"
                                 "cp.async.bulk.commit_group; cp.async.bulk.wait_group.read 0;"
                                 :: "l"(part + row * 4096 + wg * 2048), "r"(slab) : "memory");
            }
        };
        if (panel < 8) body(std::integral_constant<int, 416>{});
        else body(std::integral_constant<int, 384>{});
        // Finish bias reads and both reduction source reads before reuse.
        asm volatile("fence.proxy.async.shared::cta; barrier.cluster.arrive; barrier.cluster.wait;" ::: "memory");
    }
    if constexpr (HEAD) {
        if (!(tid & 127)) asm volatile("cp.async.bulk.wait_group 0;" ::: "memory");
    }
}

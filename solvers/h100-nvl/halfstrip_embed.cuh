#pragma once

// The caller retires all prior readers before entry, then fences global and
// shared outputs and joins the cluster before starting the next product.
__device__ __forceinline__ void halfstrip_embed(
    const int8_t* raw, const int8_t* w0, const uint32_t* b0, int8_t* scratch,
    unsigned tile_row, unsigned line, unsigned col, unsigned base) {
    constexpr unsigned A = 96 * 1024, B = A + 192 * 64, Bias = B + 4 * 256 * 64;
    static_assert(Bias + 4 * 1024 == 176 * 1024);
    const unsigned tid = threadIdx.x;
    // SW64 preserves the two low K32 offsets used by the original embedding.
    #pragma unroll
    for (unsigned i = 0; i < 2; ++i) {
        unsigned u = (tid + i * 384) * 16;
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                     :: "r"(base + A + (u ^ ((u >> 3) & 48))),
                        "l"(raw + size_t(tile_row) * 192 * 64 + u) : "memory");
    }
    #pragma unroll
    for (unsigned i = 0; i < 11; ++i) {
        unsigned v = tid + i * 384;
        if (v < 4096) {
            unsigned u = v * 16;
            unsigned panel = col + 4 * (v >> 10);
            asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                         :: "r"(base + B + (u ^ ((u >> 3) & 48))),
                            "l"(w0 + panel * 16384u + (u & 16383u)) : "memory");
        }
    }
    if (tid < 256) {
        unsigned panel = col + 4 * (tid >> 6);
        asm volatile("cp.async.cg.shared.global [%0], [%1], 16;"
                     :: "r"(base + Bias + tid * 16),
                        "l"(b0 + panel * 256 + (tid & 63) * 4) : "memory");
    }
    asm volatile("cp.async.commit_group; cp.async.wait_group 0; fence.proxy.async.shared::cta;"
                 ::: "memory");
    __syncthreads();

    constexpr uint64_t desc = (2ull << 62) | (32ull << 32) | (1ull << 16);
    const unsigned w = tid / 32, r = (tid & 31) / 4, l = tid & 3;
    const uint64_t da = desc | ((base + A + (tid / 128) * 4096) >> 4);
    #pragma unroll 1
    for (unsigned p = 0; p < 4; ++p) {
        const uint64_t db = desc | ((base + B + p * 16384) >> 4);
        uint32_t acc[128]{};
        cute::warpgroup_arrive();
        mma(da, db, acc, false, std::make_index_sequence<128>{});
        mma(da + 2, db + 2, acc, true, std::make_index_sequence<128>{});
        cute::warpgroup_commit_batch();
        cute::warpgroup_wait<0>();
        #pragma unroll
        for (auto& v : acc) cute::warpgroup_fence_operand(v);

        // b0 is already multiplied by Q_MUL. The L0 accumulator starts at zero.
        #pragma unroll
        for (int g = 0; g < 4; ++g) {
            const unsigned plane = 2 * g + l / 2;
            uint32_t z[2][4];
            #pragma unroll
            for (int n = 0; n < 4; ++n) {
                unsigned addr = base + Bias + p * 1024 + 256 * g + 64 * n + 8 * l;
                uint32_t b[4];
                asm volatile("ld.shared.v2.u32 {%0,%1}, [%2];"
                             : "=r"(b[0]), "=r"(b[1]) : "r"(addr) : "memory");
                asm volatile("ld.shared.v2.u32 {%0,%1}, [%2+32];"
                             : "=r"(b[2]), "=r"(b[3]) : "r"(addr) : "memory");
                #pragma unroll
                for (int a = 0; a < 2; ++a) {
                    auto v = acc + 32 * g + 8 * n + 2 * a;
                    z[a][n] = pack_top(v[0] * tpow::Q_MUL + b[0], v[1] * tpow::Q_MUL + b[1],
                                       v[4] * tpow::Q_MUL + b[2], v[5] * tpow::Q_MUL + b[3]);
                }
            }
            if (p < 2) {
                auto dst = scratch + (line * 8 + 4 * p + col) * 49152u;
                #pragma unroll
                for (int a = 0; a < 2; ++a) {
                    unsigned x = plane * 6144 + (16 * w + r + 8 * a) * 32 + (l & 1) * 16;
                    asm volatile("st.global.wb.v4.u32 [%0], {%1,%2,%3,%4};"
                                 :: "l"(dst + (x ^ ((x >> 3) & 16))),
                                    "r"(z[a][0]), "r"(z[a][1]), "r"(z[a][2]), "r"(z[a][3]) : "memory");
                }
            } else {
                // Channels 8..11 live at A, 12..15 at B in 256-channel units.
                const unsigned dst = base + (p - 2) * 49152 + (l & 1) * 8;
                #pragma unroll
                for (int n = 0; n < 4; ++n)
                    asm volatile("st.shared.v2.u32 [%0], {%1,%2};"
                                 :: "r"(dst + halfstrip_xoff(w, r, plane, n)),
                                    "r"(z[0][n]), "r"(z[1][n]) : "memory");
            }
        }
    }
}

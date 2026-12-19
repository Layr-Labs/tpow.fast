#pragma once

// Only CTA-local shared operands are released. The producer reacquires
// each slot and orders the asynchronous overwrite after all reader fences.
__device__ __forceinline__ void square_empty(unsigned bar, unsigned phase) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.relaxed.cluster.shared::cta.b64 p, [%0], %1;\n"
                 "@!p bra again; "
                 "fence.acquire.sync_restrict::shared::cluster.cluster; "
                 "fence.proxy.async::generic.acquire.sync_restrict::shared::cluster.cluster; }"
                 :: "r"(bar), "r"(phase) : "memory");
}

__device__ __forceinline__ void square_ready(unsigned bar, unsigned phase) {
    asm volatile("{ .reg .pred p;\n"
                 "again: mbarrier.try_wait.parity.relaxed.cluster.shared::cta.b64 p, [%0], %1, 10000000;\n"
                 "@!p bra again; "
                 "fence.acquire.sync_restrict::shared::cluster.cluster; }"
                 :: "r"(bar), "r"(phase) : "memory");
}

__device__ __forceinline__ uint4 square_load(unsigned p) {
    uint4 v;
    asm volatile("ldmatrix.sync.aligned.m8n8.x4.shared.b16 {%0,%1,%2,%3}, [%4];"
                 : "=r"(v.x), "=r"(v.y), "=r"(v.z), "=r"(v.w) : "r"(p) : "memory");
    return v;
}

// WG1 covers all rows 64..127, with a separate 64-column square per warp.
__device__ __forceinline__ void square_stage(unsigned base, unsigned tid, uint32_t* c, unsigned slot) {
    const unsigned lane = tid & 31, w = (tid >> 5) & 3;
    // Each half warp holds one pair of X/W origins per K32 and slot.
    // Keep the rank tag separate. W origins have ten low zero bits.
    const unsigned l0 = lane & 15, tag = base & ~0x3ffffu;
    const unsigned p = (base & 0x3ffffu) + (l0 >> 2) * kPanelBytes;
    const unsigned x0 = p + 8192 + 4096 * ((l0 >> 1) & 1) + 32 * (l0 & 1);
    const unsigned w0 = p + kXBytes + 8192 * (l0 & 3) + 2048 * w;
    const unsigned address = x0 | (w0 << 9);
    const unsigned a = tag | wire::xvec<64>(lane % 16, lane / 16);
    const unsigned b = tag | wire::panel_byte<32>((lane / 16) * 8 + lane % 8, 16 * ((lane / 8) % 2));
    #pragma unroll 1
    for (int l = 0; l < 8; ++l) {
        const unsigned pair = __shfl_sync(0xffffffff, address, l + 8 * slot);
        const unsigned xs = (pair & 0x3ffffu) ^ a;
        const unsigned bs = ((pair >> 9) & 0x3fc00u) | b;
        uint4 x[4];
        #pragma unroll
        for (int i = 0; i < 4; ++i) x[i] = square_load(xs + i * 1024);
        uint4 curr = square_load(bs);
        #pragma unroll
        for (int j = 0; j < 4; ++j) {
            uint4 y = curr;
            if (j < 3) {
                curr = square_load(bs + (j + 1) * 512);
                __syncwarp();
            }
            #pragma unroll
            for (int i = 0; i < 4; ++i) {
                mma16832(c + i*32 + j*8,     x[i].x, x[i].y, x[i].z, x[i].w, make_uint2(y.x, y.y));
                mma16832(c + i*32 + j*8 + 4, x[i].x, x[i].y, x[i].z, x[i].w, make_uint2(y.z, y.w));
            }
        }
    }
}

__device__ __forceinline__ void square_output(uint32_t* c, int row, int col, const uint32_t* bias,
                                               int8_t* y, uint32_t* next) {
    const int tid = __shfl_sync(0xffffffff, threadIdx.x, 0) + (threadIdx.x & 31);
    int w = (tid >> 5) & 3, lane = tid & 3;
    #pragma unroll
    for (int g = 0; g < 4; ++g) {
        uint32_t v[2][16];
        #pragma unroll
        for (int j = 0; j < 8; ++j) {
            uint2 b = *reinterpret_cast<const uint2*>(bias + w * 64 + j * 8 + lane * 2);
            #pragma unroll
            for (int i = 0; i < 2; ++i) {
                int a = g * 32 + j * 4 + i * 2;
                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
            }
        }
        #pragma unroll
        for (int i = 0; i < 2; ++i) {
            uint32_t* p = v[i];
            uint4 z = make_uint4(pack_top(p[0], p[1], p[2], p[3]),
                                 pack_top(p[4], p[5], p[6], p[7]),
                                 pack_top(p[8], p[9], p[10], p[11]),
                                 pack_top(p[12], p[13], p[14], p[15]));
            int channel = col + w * 64;
            int8_t* dst = y + act_offset_tile(unsigned(channel) >> 7, row) + 8192
                + wire::xvec<64>((tid & 31) / 4, (w % 2) * 4 + lane) + g * 1024 + i * 512;
            asm volatile("st.global.cs.v4.u32 [%0], {%1,%2,%3,%4};"
                         :: "l"(dst), "r"(z.x), "r"(z.y), "r"(z.z), "r"(z.w) : "memory");
        }
    }
}

// Both consumer branches execute the same nonaligned named barrier.
__device__ __forceinline__ void square_bias_join(unsigned iter) {
    if (blockIdx.x >= kSideBlocks - 4 && (iter == 31 || iter == 63)) {
        asm volatile("fence.proxy.async.shared::cta; barrier.sync 5, 384;" ::: "memory");
    }
}

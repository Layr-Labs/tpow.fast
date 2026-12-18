#pragma once

// Successor-grid embedding in an independent four-warp CTA. The related
// e1601e70 solver uses warp fragments in L4. The alternating buffers and
// cross-bundle handoff follow ad67ec55. Only the next grid consumes the result.
namespace companion {
constexpr unsigned grid = kRows / 16;
constexpr unsigned phase = grid / 3;
constexpr unsigned min_full = grid - 792 + 1;
constexpr unsigned ordinary_bytes = kBiasOffset + kBiasBytes;
static_assert(kBundle == 4 && kBuffers == 2 && grid == 12672 && phase == 4224);
static_assert(kActRows == 384 && (phase * 16) % kActRows == 0 && phase % 4 == 0);
static_assert(ordinary_bytes == 230432 && kMainBlocks == 112 && kMidBlocks == 8);

struct alignas(16) WB {
    uint4 z[32];
    uint2 b[4];
};
static_assert(sizeof(WB) == 544);

struct Plan {
    bool enabled = false;
    WB* wb = nullptr;
    int8_t* extra = nullptr;
    cudaStream_t stream = nullptr;
    cudaEvent_t admitted = nullptr, done = nullptr;
    cudaEvent_t start[3]{}, joined[3]{}, finished[3]{};
    cudaEvent_t control_start = nullptr, control_end = nullptr, paired_end = nullptr;
    cudaGraphExec_t graphs[kBuffers][kBundle]{};
};

// One warp packs eight output channels in m16n8k32 B operand order.
// Each record contains four 4-byte words per lane, followed by scaled biases.
__device__ __forceinline__ unsigned channel(unsigned s, unsigned r) {
    return wire::logical(16 * (s / 2) + 4 * (r / 2) + 2 * (s % 2) + r % 2);
}
__global__ void __launch_bounds__(128)
pack(const int8_t* w, const uint32_t* bias, WB* wb) {
    const unsigned s = blockIdx.x * 4 + threadIdx.x / 32;
    const unsigned l = threadIdx.x % 32;
    const auto* p = reinterpret_cast<const uint32_t*>(w + 64 * channel(s, l / 4)) + l % 4;
    wb[s].z[l] = make_uint4(p[0], p[4], p[8], p[12]);
    if (l < 4) wb[s].b[l] = make_uint2(bias[channel(s, 2*l)], bias[channel(s, 2*l + 1)]);
}

__global__ void __launch_bounds__(128, 16)
embed(const tpow_embed_v4::EmbedInput* desc, unsigned start, const WB* p, int8_t* y) {
    // One unit per warp. For a padded unit the X data stay zero. Only a
    // valid counter is ever added to the 64-bit absolute PRG base.
    unsigned unit = blockIdx.x * 4 + threadIdx.x / 32;
    unsigned l = threadIdx.x % 32;
    unsigned cnt = (start + unit) * 32 + l;
    unsigned x[8]{};
    if (cnt < desc->blocks) {
        tpow::prg_block_mid(desc->mid, desc->first + cnt, x);
        #pragma unroll
        for (auto& a : x) a = tpow::bswap32(a);
    }
    // Transpose the two counter-selector bits with the low two word
    // index bits, then permute warp lanes into the A fragment order.
    #pragma unroll
    for (unsigned q = 0; q < 2; q++) {
        unsigned k = 1u << q, s = q ? 16 : 1;
        #pragma unroll
        for (unsigned j = 0; j < 8; j++) if (!(j & k)) {
            auto a = x[j], b = x[j + k];
            auto v = __shfl_xor_sync(0xffffffff, (l & s) ? a : b, s);
            x[j] = (l & s) ? v : a;
            x[j + k] = (l & s) ? b : v;
        }
    }
    unsigned a[8];
    unsigned mask = (l >> 2) * 2 + (l & 1) + (l & 2) * 8;
    #pragma unroll
    for (unsigned j = 0; j < 8; j++)
        a[j] = __shfl_sync(0xffffffff, x[(j & 4)/4 + 2*(j & 1) + 2*(j & 2)], mask);
    unsigned r = unit * 16 + l / 4;
    unsigned o = r/384 * (4096*384) + r%384/64 * 8192 + (r & 63)*64 + (l & 3)*4;
    #pragma unroll 1
    for (unsigned g = 0; g < 256; g++) {
        unsigned u[2], v[2];
        #pragma unroll
        for (unsigned j = 0; j < 2; j++) {
            uint4 z;
            asm volatile("ld.global.v4.u32 {%0,%1,%2,%3},[%4];"
                         : "=r"(z.x), "=r"(z.y), "=r"(z.z), "=r"(z.w)
                         : "l"(p[2*g+j].z + l) : "memory");
            unsigned c[4]{};
            #pragma unroll
            for (unsigned k = 0; k < 2; k++)
                asm volatile("mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 "
                             "{%0,%1,%2,%3},{%4,%5,%6,%7},{%8,%9},{%0,%1,%2,%3};"
                             : "+r"(c[0]), "+r"(c[1]), "+r"(c[2]), "+r"(c[3])
                             : "r"(a[4*k]), "r"(a[4*k+1]), "r"(a[4*k+2]), "r"(a[4*k+3]),
                               "r"(k ? z.z : z.x), "r"(k ? z.w : z.y));
            uint2 d;
            asm volatile("ld.global.v2.u32 {%0,%1},[%2];"
                         : "=r"(d.x), "=r"(d.y) : "l"(p[g*2+j].b + l%4) : "memory");
            u[j] = __byte_perm(c[0]*tpow::Q_MUL + d.x, c[1]*tpow::Q_MUL + d.y, 0x7373);
            v[j] = __byte_perm(c[2]*tpow::Q_MUL + d.x, c[3]*tpow::Q_MUL + d.y, 0x7373);
            asm volatile("" :: "r"(u[j]), "r"(v[j]) : "memory");
        }
        // Each pair of rows lies in one SW64 plane, separated by 8 rows.
        unsigned off = o + (g/8)*49152 + ((g & 4) << 10) + (((g ^ (l/8)) & 3)*16);
        asm volatile("st.global.cs.u32 [%0],%1;st.global.cs.u32 [%0+512],%2;"
                     :: "l"(y + off), "r"(__byte_perm(u[0], u[1], 0x5410)),
                        "r"(__byte_perm(v[0], v[1], 0x5410)) : "memory");
    }
}
} // namespace companion

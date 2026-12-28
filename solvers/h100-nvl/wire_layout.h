#pragma once
#include <stdint.h>
#ifndef TPOW_X_SWIZZLE
#define TPOW_X_SWIZZLE 64
#endif
#ifndef TPOW_W_SWIZZLE
#define TPOW_W_SWIZZLE 32
#endif
#ifdef __CUDACC__
#define WIRE_HD __host__ __device__
#else
#define WIRE_HD
#endif
#ifndef TPOW_W_CORE
#define TPOW_W_CORE 2 // weights without swizzle: slabs of 16*TPOW_W_CORE bytes, eight rows x 16 bytes contiguous. 0: the XOR swizzle.
#endif
#ifndef TPOW_X_CORE
#if defined(__CUDACC_VER_MAJOR__) && __CUDACC_VER_MAJOR__ < 13
#define TPOW_X_CORE 0
#else
#define TPOW_X_CORE 1 // activations without swizzle: the same 512-byte blocks, 8x16 core matrices contiguous. 0: SW64 XOR swizzle.
#endif
#endif
namespace wire {
#ifndef TPOW_LOW_MODE
#define TPOW_LOW_MODE 1
#endif
#define WIRE_HD_LOW __device__ __forceinline__
// Low descriptor word: start address and leading offset, 16-byte units. The no-swizzle mode reads the leading offset, so the
// cluster rank that sits above bit 23 of the address must be masked off. The swizzled modes ignore that field: both operands share the word.
WIRE_HD_LOW unsigned desc_low(unsigned base) {
#if TPOW_W_CORE || TPOW_X_CORE
    static_assert(TPOW_W_CORE != 1 || TPOW_X_CORE == 0);
    constexpr unsigned lead = (TPOW_W_CORE == 1 ? 256u : 8u) << 16;
#if TPOW_LOW_MODE == 1   // The one shared array sits at 1024 in every kernel (checked in the SASS).
    return (1024u >> 4) + lead;
#elif TPOW_LOW_MODE == 2 // The same constant, opaque to the compiler.
    unsigned v = (1024u >> 4) + lead; asm("" : "+r"(v)); return v;
#elif TPOW_LOW_MODE == 3
    unsigned v; asm("bfe.u32 %0, %1, 4, 14;" : "=r"(v) : "r"(base)); return v + lead;
#else
    return ((base & 0x3ffffu) >> 4) + lead;
#endif
#else
    return (base >> 4) + (1u << 16);
#endif
}
static_assert(TPOW_X_SWIZZLE==128 || TPOW_X_SWIZZLE==64 || TPOW_X_SWIZZLE==32);
static_assert(TPOW_W_SWIZZLE==128 || TPOW_W_SWIZZLE==64 || TPOW_W_SWIZZLE==32);
static_assert(0<=TPOW_W_CORE && TPOW_W_CORE<=2 && (TPOW_X_CORE==0 || TPOW_X_CORE==1), "advance_ss steps fit W_CORE 0..2 and X_CORE 0..1");
// One 32 KiB tile remains a single linear multicast. Planes start on
// 8 KiB boundaries. The K-major swizzle XORs byte bits starting at 4
// with the corresponding bits starting at 7 (PTX Swizzle<B,4,3>).
template<unsigned W>
WIRE_HD constexpr unsigned panel_byte(unsigned r,unsigned k) {
#if TPOW_W_CORE == 1
    return (k/16)*4096 + r*16 + (k&15);
#elif TPOW_W_CORE
    constexpr unsigned S=16*TPOW_W_CORE; return (k/S)*256*S + (r/8)*8*S + ((k%S)/16)*128 + (r&7)*16 + (k&15);
#endif
    const unsigned x=(k/W)*256*W + r*W + k%W;
    return x ^ ((x>>3)&(W-16));
}
#ifndef TPOW_W_GROUP4
#define TPOW_W_GROUP4 0
#endif
// 4-strip weight grouping: [cluster_grp:2][panel:5][strip_in_grp:2] places every 4x4 cluster's
// 4 MiB weight working set into exactly two contiguous 2 MiB hugepages (128 KiB panel stride).
WIRE_HD constexpr unsigned strip_origin(unsigned fc) {
    if constexpr (TPOW_W_GROUP4 != 0)
        return (fc * 0x108000u) & 0xc18000u;
    return fc * 256u * 128u;
}
WIRE_HD constexpr unsigned panel_origin(unsigned panel, unsigned col) {
    if constexpr (TPOW_W_GROUP4 != 0)
        return (((col >> 8) * 0x108000u) & 0xc18000u) + (panel << 17);
    return (panel * 4096u + (col & ~255u)) * 128u;
}
constexpr unsigned kWPanelStride = (TPOW_W_GROUP4 != 0) ? (1u << 17) : (4096u * 128u);
template<unsigned W>
WIRE_HD constexpr unsigned address(unsigned row,unsigned packed_k) {
    return panel_origin(packed_k >> 7, row) + panel_byte<W>(row & 255u, packed_k & 127u);
}
template<unsigned W>
WIRE_HD constexpr unsigned prg_vector(unsigned off,unsigned i) {
    if constexpr(W==128) return ((off&~63u)+16*i)^((off>>3)&112);
    return (off&~32767u)+panel_byte<W>((off>>7)&255,(off&64)+16*i);
}
template<unsigned W>
WIRE_HD constexpr uint64_t descriptor_high() {
#if TPOW_W_CORE
    return uint64_t(8*TPOW_W_CORE)<<32;
#endif
    return ((W==128?1ull:W==64?2ull:3ull)<<62)|(uint64_t(W/2)<<32);
}
// W planes span a CTA, X planes span one warpgroup. Both descriptors
// encode the starting address in units of 16 bytes.
template<unsigned W,unsigned Rows=256>
WIRE_HD constexpr unsigned mma_step(unsigned j) {
#if TPOW_W_CORE
    constexpr unsigned S=16*TPOW_W_CORE; return TPOW_W_CORE==1 ? j*2*Rows : ((j*32/S)*Rows*S + ((j*32%S)/16)*128)/16;
#endif
    return (j*32/W)*Rows*(W/16)+(j*32%W)/16;
}
static_assert(mma_step<TPOW_W_SWIZZLE>(1)==512 && mma_step<TPOW_W_SWIZZLE>(2)==1024 && mma_step<TPOW_W_SWIZZLE>(3)==1536, "advance_ss has these steps written in");
WIRE_HD constexpr uint64_t x_descriptor_high() {
#if TPOW_X_CORE
    return 32ull << 32; // SW0, SBO = 512 B (32 * 16 B); LBO = 128 B (8 << 16) shared via desc_low
#else
    return (2ull << 62) | (32ull << 32); // SW64, SBO = 512 B
#endif
}
WIRE_HD constexpr unsigned x_mma_step(unsigned j) {
#if TPOW_X_CORE
    return (j / 2u) * 256u + (j % 2u) * 16u;
#else
    return (j / 2u) * 256u + (j % 2u) * 2u;
#endif
}
constexpr int kXAdvSmall = TPOW_X_CORE ? 16 : 2;
constexpr int kXAdvHalf  = TPOW_X_CORE ? 240 : 254;
constexpr int kXAdvFwd   = TPOW_X_CORE ? 3312 : 3326;
constexpr int kXAdvBwd   = TPOW_X_CORE ? -3856 : -3842;
// Each 64x128 group occupies 8192 bytes. The store at row + 8
// uses the same XOR and advances exactly 8*X bytes within its plane.
template<unsigned X>
WIRE_HD constexpr unsigned xvec(unsigned r,unsigned v) {
#if TPOW_X_CORE
    return r/64*8192 + (v/4)*4096 + (r%64/8)*512 + (v%4)*128 + (r%8)*16;
#endif
    const unsigned x=r/64*8192+(v*16/X)*64*X+(r%64)*X+(v*16%X);
    return x ^ ((x>>3)&(X-16));
}
WIRE_HD constexpr unsigned packed(unsigned k) {
    return (k&~63u)+(k&6)*8+((k>>2)&14)+(k&1);
}
WIRE_HD constexpr unsigned logical(unsigned k) {
    return (k&~63u)+(k&14)*4+((k>>3)&6)+(k&1);
}
}
#undef WIRE_HD

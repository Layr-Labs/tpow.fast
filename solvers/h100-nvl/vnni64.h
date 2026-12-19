#pragma once
// Zen 4 suffix microkernel. 6x64 shape inspired by 0xChqrles 8b4068ac.
// Stave: hold a 256x64 weight stave in L1 across a slab of rows.
// Only one 32x64 int32 page lives between visits. The page is private
// to the worker. Requantize only after the sixteenth visit.
// Each K4 step broadcasts one 4-byte activation to four independent N
// fragments. No separate requant pass.
// A and Y are [M/32][K/64 or N/64][32][64]. B is GPU packed into
// [N/64][K/4][64][4], with the unsigned correction folded into bias.
#define ROW64(X) X(0,0,1,2,3) X(64,4,5,6,7) X(128,8,9,10,11) X(192,12,13,14,15)
#define EXTRA64(X) X(256,16,17,18,19) X(320,20,21,22,23)
#define ZERO64(r) "vpxord %%zmm" #r ",%%zmm" #r ",%%zmm" #r "\n\t"
#define START64(off,a,b,c,d) ZERO64(a) ZERO64(b) ZERO64(c) ZERO64(d)
#define DOT64(r,s) "vpdpbusd %%zmm" #s ",%%zmm28,%%zmm" #r "\n\t"
#define MAC64(off,h,b,c,d) "vpbroadcastd " #off "(%[a]),%%zmm28\n\t" \
    DOT64(h,24) DOT64(b,25) DOT64(c,26) DOT64(d,27)
#define SAVE64(off,r,l) \
    "vpmulld %%zmm29,%%zmm" #r ",%%zmm" #r "\n\t" \
    "vpaddd " #l "*64(%[bias]),%%zmm" #r ",%%zmm" #r "\n\t" \
    "vpsrld $24,%%zmm" #r ",%%zmm" #r "\n\t" \
    "vpxord %%zmm30,%%zmm" #r ",%%zmm" #r "\n\t" \
    "vpmovdb %%zmm" #r "," #off "+" #l "*16(%[out])\n\t"
#define END64(off,a,b,c,d) SAVE64(off,a,0) SAVE64(off,b,1) SAVE64(off,c,2) SAVE64(off,d,3)
#define FILL64(off,r,l) "vmovdqa64 " #off "*4+" #l "*64(%[part]),%%zmm" #r "\n\t"
#define HOLD64(off,r,l) "vmovdqa64 %%zmm" #r "," #off "*4+" #l "*64(%[part])\n\t"
#define LOAD64(off,a,b,c,d) FILL64(off,a,0) FILL64(off,b,1) FILL64(off,c,2) FILL64(off,d,3)
#define KEEP64(off,a,b,c,d) HOLD64(off,a,0) HOLD64(off,b,1) HOLD64(off,c,2) HOLD64(off,d,3)
#define QUANT64 "vpbroadcastd %k[mul],%%zmm29\n\tvpbroadcastd %k[sign],%%zmm30\n\t"
#define TILE64(R,INIT,PRE,POST) \
    asm volatile(R(INIT) \
        "mov $4,%%ecx\n\t" \
        "1: mov $16,%%eax\n\t" \
        "2: vmovdqa64 0(%[b]),%%zmm24\n\t" \
        "vmovdqa64 64(%[b]),%%zmm25\n\t" \
        "vmovdqa64 128(%[b]),%%zmm26\n\t" \
        "vmovdqa64 192(%[b]),%%zmm27\n\t" \
        R(MAC64) \
        "add $4,%[a]\n\tadd $256,%[b]\n\t" \
        "dec %%eax\n\tjnz 2b\n\t" \
        "add $1984,%[a]\n\tdec %%ecx\n\tjnz 1b\n\t" \
        PRE R(POST) \
        : [a] "+&r"(left), [b] "+&r"(right) \
        : [part] "r"(part), [bias] "r"(bias), [out] "r"(out), [mul] "r"(tpow::Q_MUL), [sign] "r"(128) \
        : "cc","memory","eax","ecx","zmm0","zmm1","zmm2","zmm3","zmm4","zmm5", \
          "zmm6","zmm7","zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14", \
          "zmm15","zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23", \
          "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29","zmm30")
#define SIX64(X) ROW64(X) EXTRA64(X)
// All strides below are bytes except for the partials and bias.
// 4 K64 panels advance A by 4*2048 and B by 256*64.
template<bool first,bool last>
__attribute__((target("avx512f,avx512bw,avx512vnni")))
inline void stave64(const int8_t* a,const int8_t* w,uint32_t* scratch,
                    const uint32_t* bias,int8_t* dst) {
    for(int r=0;r<32;r+=(r<24?6:4)) {
        auto* left=a+r*64;
        auto* right=w;
        auto* out=dst+r*64;
        auto* part=scratch+r*64;
        if(r<24) {
            if constexpr(first) { TILE64(SIX64,START64,,KEEP64); }
            else if constexpr(last) { TILE64(SIX64,LOAD64,QUANT64,END64); }
            else { TILE64(SIX64,LOAD64,,KEEP64); }
        } else {
            if constexpr(first) { TILE64(ROW64,START64,,KEEP64); }
            else if constexpr(last) { TILE64(ROW64,LOAD64,QUANT64,END64); }
            else { TILE64(ROW64,LOAD64,,KEEP64); }
        }
    }
}
__attribute__((target("avx512f,avx512bw,avx512vnni")))
bool hidden64(Args& arg,int count,const int8_t* a,const int8_t* w,const uint32_t* b,int8_t* y) {
    static_assert(width==4096);
    auto* part=arg.batch.stave;
    for(int z=0;z<width;z+=64) {
        if(!budget()) return false;
        int j=arg.reverse ? width-64-z : z;
        for(int m=0;m<count;m+=32) {
            const auto* src=a+m*width;
            const auto* weight=w+j*width;
            auto* dst=y+m*width+j*32;
            stave64<true,false>(src,weight,part,b+j,dst);
            for(int k=256;k<width-256;k+=256)
                stave64<false,false>(src+k*32,weight+k*64,part,b+j,dst);
            stave64<false,true>(src+(width-256)*32,weight+(width-256)*64,part,b+j,dst);
        }
    }
    return true;
}
#undef QUANT64
#undef FILL64
#undef HOLD64
#undef LOAD64
#undef KEEP64
#undef TILE64
#undef SIX64
#undef ROW64
#undef EXTRA64
#undef ZERO64
#undef START64
#undef DOT64
#undef MAC64
#undef SAVE64
#undef END64

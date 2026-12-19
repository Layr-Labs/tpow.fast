#pragma once
// Capstan: each worker walks a 128 KiB [K/4][32][4] slab. Keep
// twelve pairs of vectors in flight, sharing one B pair per K4.
// Two twelve-row and one eight-row sweep consume each 32-row atom.
#define LOW32(X) X(0,0,1) X(64,2,3) X(128,4,5) X(192,6,7)
#define EIGHT32(X) LOW32(X) X(256,8,9) X(320,10,11) X(384,12,13) X(448,14,15)
#define TWELVE32(X) EIGHT32(X) X(512,16,17) X(576,18,19) X(640,20,21) X(704,22,23)
#define CLEAR32(r) "vpxord %%zmm" #r ",%%zmm" #r ",%%zmm" #r "\n\t"
#define INIT32(off,a,b) CLEAR32(a) CLEAR32(b)
#define MAC32(off,a,b) "vpbroadcastd " #off "(%[x]),%%zmm26\n\t" \
    "vpdpbusd %%zmm24,%%zmm26,%%zmm" #a "\n\t" \
    "vpdpbusd %%zmm25,%%zmm26,%%zmm" #b "\n\t"
// The bias already includes the 128 * sum(W) correction. Adding bit
// 31 rather than XORing bit 7 after shifting gives the same low byte.
#define OUT32(off,r,b,l) "vpmulld %%zmm29,%%zmm" #r ",%%zmm" #r "\n\t" \
    "vpaddd %%zmm" #b ",%%zmm" #r ",%%zmm" #r "\n\t" \
    "vpsrld $24,%%zmm" #r ",%%zmm" #r "\n\t" \
    "vpmovdb %%zmm" #r "," #off "+" #l "(%[out])\n\t"
#define STORE32(off,a,b) OUT32(off,a,27,0) OUT32(off,b,28,16)
#define TILE32(R) \
    asm volatile(R(INIT32) \
        "mov $64,%%ecx\n\t" \
        "1: mov $16,%%eax\n\t" \
        "2: vmovdqa64 0(%[w]),%%zmm24\n\t" \
        "vmovdqa64 64(%[w]),%%zmm25\n\t" \
        R(MAC32) \
        "add $4,%[x]\n\tadd $128,%[w]\n\t" \
        "dec %%eax\n\tjnz 2b\n\t" \
        "add $1984,%[x]\n\tdec %%ecx\n\tjnz 1b\n\t" \
        "vpbroadcastd %k[mul],%%zmm29\n\t" \
        "vpbroadcastd %k[sign],%%zmm30\n\t" \
        "vpxord 0(%[bias]),%%zmm30,%%zmm27\n\t" \
        "vpxord 64(%[bias]),%%zmm30,%%zmm28\n\t" \
        R(STORE32) \
        : [x] "+&r"(left), [w] "+&r"(right) \
        : [bias] "r"(bias), [out] "r"(out), [mul] "r"(tpow::Q_MUL), [sign] "r"(0x80000000u) \
        : "cc","memory","eax","ecx","zmm0","zmm1","zmm2","zmm3","zmm4","zmm5", \
          "zmm6","zmm7","zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14", \
          "zmm15","zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23", \
          "zmm24","zmm25","zmm26","zmm27","zmm28","zmm29","zmm30")
__attribute__((target("avx512f,avx512bw,avx512vnni")))
bool hidden32(Args& arg,int count,const int8_t* a,const int8_t* w,const uint32_t* b,int8_t* y) {
    static_assert(width==4096);
    for(int z=0;z<width;z+=32) {
        if(!budget()) return false;
        int j=arg.reverse ? width-32-z : z;
        const uint32_t* bias=b+j;
        for(int m=0;m<count;m+=32) {
            for(int r=0;r<32;r+=12) {
                auto* left=a+m*width+r*64;
                auto* right=w+j*width;
                auto* out=y+m*width+(j/64)*2048+(j%64)+r*64;
                if(r<24) { TILE32(TWELVE32); }
                else { TILE32(EIGHT32); }
            }
        }
    }
    return true;
}
#undef TILE32
#undef TWELVE32
#undef EIGHT32
#undef LOW32
#undef CLEAR32
#undef INIT32
#undef MAC32
#undef OUT32
#undef STORE32

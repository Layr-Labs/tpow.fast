#pragma once
// Spargrid: 84 three-rail weight streams and two two-rail streams.
// Each rail is 16 channels; different rails can land in different N64
// panels. Each broadcast updates three independent output vectors.
#define SPAR_ROWS(F) F(0,0,1,2) F(64,3,4,5) F(128,6,7,8) F(192,9,10,11) \
                     F(256,12,13,14) F(320,15,16,17) F(384,18,19,20) F(448,21,22,23)
#define SPAR_CLR(a) "vpxord %%zmm" #a ",%%zmm" #a ",%%zmm" #a "\n\t"
#define SPAR_ZERO(off,a,b,c) SPAR_CLR(a) SPAR_CLR(b) SPAR_CLR(c)
#define SPAR_DOT(a,b) "vpdpbusd %%zmm" #b ",%%zmm27,%%zmm" #a "\n\t"
#define SPAR_PAIR(off,a,b,c) "vpbroadcastd " #off "(%[x]),%%zmm27\n\t" SPAR_DOT(a,24) SPAR_DOT(b,25)
#define SPAR_TRI(off,a,b,c) SPAR_PAIR(off,a,b,c) SPAR_DOT(c,26)
#define SPAR_PUT(off,a,n) \
    "vpmulld %%zmm28,%%zmm" #a ",%%zmm" #a "\n\t" \
    "vpaddd " #n "*64(%[bias]),%%zmm" #a ",%%zmm" #a "\n\t" \
    "vpsrld $24,%%zmm" #a ",%%zmm" #a "\n\t" \
    "vpmovdb %%zmm" #a "," #off "(%[y" #n "])\n\t"
#define SPAR_OUT2(off,a,b,c) SPAR_PUT(off,a,0) SPAR_PUT(off,b,1)
#define SPAR_OUT3(off,a,b,c) SPAR_OUT2(off,a,b,c) SPAR_PUT(off,c,2)
#define SPAR_RUN(load,op,step,save) \
    asm volatile(SPAR_ROWS(SPAR_ZERO) \
        "mov $64,%%ecx\n\t" \
        "1: mov $16,%%eax\n\t" \
        "2: vmovdqa64 0(%[w]),%%zmm24\n\t" \
        "vmovdqa64 64(%[w]),%%zmm25\n\t" load \
        SPAR_ROWS(op) \
        "add $4,%[x]\n\tadd $" #step ",%[w]\n\tdec %%eax\n\tjnz 2b\n\t" \
        "add $1984,%[x]\n\tdec %%ecx\n\tjnz 1b\n\t" \
        "vpbroadcastd %k[mul],%%zmm28\n\t" SPAR_ROWS(save) \
        : [x] "+&r"(x), [w] "+&r"(right) \
        : [bias] "r"(bias), [mul] "r"(tpow::Q_MUL), [y0] "r"(y0), [y1] "r"(y1), [y2] "r"(y2) \
        : "cc","memory","eax","ecx","zmm0","zmm1","zmm2","zmm3","zmm4","zmm5", \
          "zmm6","zmm7","zmm8","zmm9","zmm10","zmm11","zmm12","zmm13","zmm14", \
          "zmm15","zmm16","zmm17","zmm18","zmm19","zmm20","zmm21","zmm22","zmm23", \
          "zmm24","zmm25","zmm26","zmm27","zmm28")

__attribute__((target("avx512f,avx512bw,avx512vnni")))
bool hidden48(Args& arg, int count, const int8_t* a, const int8_t* w,
              const uint32_t* b, int8_t* y) {
    static_assert(width==84*48+2*32);
    for (int p=0;p<86;++p) {
        if (!budget()) return false;
        const int slot=arg.reverse ? 85-p : p;
        const int j=slot<84 ? slot*48 : 4032+(slot-84)*32;
        const auto* bias=b+j;
        for(int m=0;m<count;m+=32) for(int r=0;r<32;r+=8) {
            auto* x=a+m*width+r*64;
            auto* right=w+j*width;
            auto rail=[&](int col) {return y+m*width+r*64+col/64*2048+col%64;};
            auto* y0=rail(j);
            auto* y1=rail(j+16);
            auto* y2=slot<84 ? rail(j+32) : y0;
            if(slot<84) { SPAR_RUN("vmovdqa64 128(%[w]),%%zmm26\n\t",SPAR_TRI,192,SPAR_OUT3); }
            else { SPAR_RUN("",SPAR_PAIR,128,SPAR_OUT2); }
        }
    }
    return true;
}
#undef SPAR_RUN
#undef SPAR_OUT3
#undef SPAR_OUT2
#undef SPAR_PUT
#undef SPAR_TRI
#undef SPAR_PAIR
#undef SPAR_DOT
#undef SPAR_ZERO
#undef SPAR_CLR
#undef SPAR_ROWS

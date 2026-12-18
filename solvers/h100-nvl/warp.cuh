struct Shuttle {
    const uint4* x;
    const uint4* w;
    const uint2* b;
};

__device__ __forceinline__ void stripe(Shuttle p, unsigned tile, unsigned group, int8_t* y) {
    const unsigned tid=threadIdx.x;
    const unsigned lane=tid%32;
    const unsigned warp=tid/32;
    const unsigned unit=12*tile+warp;
    const uint4 a=p.x[unit*64+lane];
    const uint4 a1=p.x[unit*64+lane+32];
    uint32_t u[4],v[4];
    #pragma unroll
    for(unsigned j=0;j<4;++j) {
        uint4 b;
        asm volatile("ld.global.v4.u32 {%0,%1,%2,%3},[%4];"
                     :"=r"(b.x),"=r"(b.y),"=r"(b.z),"=r"(b.w)
                     :"l"(p.w+(group*4+j)*32+lane):"memory");
        uint32_t c[4]={};
        mma16832(c,a.x,a.y,a.z,a.w,make_uint2(b.x,b.y));
        mma16832(c,a1.x,a1.y,a1.z,a1.w,make_uint2(b.z,b.w));
        uint2 d;
        asm volatile("ld.global.v2.u32 {%0,%1},[%2];"
                     :"=r"(d.x),"=r"(d.y):"l"(p.b+(group*4+j)*4+(lane&3)):"memory");
        uint32_t l0=c[0]*tpow::Q_MUL+d.x;
        uint32_t l1=c[1]*tpow::Q_MUL+d.y;
        uint32_t h0=c[2]*tpow::Q_MUL+d.x;
        uint32_t h1=c[3]*tpow::Q_MUL+d.y;
        u[j]=__byte_perm(l0,l1,0x7373);
        v[j]=__byte_perm(h0,h1,0x7373);
    }
    uint2 z0=make_uint2(__byte_perm(u[0],u[1],0x5410),__byte_perm(u[2],u[3],0x5410));
    uint2 z1=make_uint2(__byte_perm(v[0],v[1],0x5410),__byte_perm(v[2],v[3],0x5410));
    const unsigned row=(warp%4)*16+lane/4;
    unsigned dst=act_offset_tile(group/4,tile)+8192*(warp/4)
                 +wire::xvec<64>(row,(group%4)*2+lane%4/2)+(lane&1)*8;
    asm volatile("st.global.cs.v2.u32 [%0], {%1,%2};"::"l"(y+dst),"r"(z0.x),"r"(z0.y):"memory");
    asm volatile("st.global.cs.v2.u32 [%0], {%1,%2};"::"l"(y+dst+512),"r"(z1.x),"r"(z1.y):"memory");
}

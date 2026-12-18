// Each packet combines a SW32 low half for WGMMA, a lane-paired
// high half for the two warp MMAs and sixteen scaled biases.
// In the warp-only variant both halves use the latter pairing.
template<bool WarpOnly>
__global__ void slip_pack(const int8_t* src,const uint32_t* b,int8_t* dst) {
    unsigned i=blockIdx.x*256+threadIdx.x;
    unsigned offset=WarpOnly?sill::warp_offset(i):slip::address(i);
    auto* d=reinterpret_cast<uint4*>(dst+offset);
    auto* r=src+slip::source(i/4)*64;
    if(WarpOnly || (i&2)){
        r+=16*(i&2);
        const uint2 a=*reinterpret_cast<const uint2*>(r+8*(i&1));
        const uint2 z=*reinterpret_cast<const uint2*>(r+16+8*(i&1));
        *d=make_uint4(a.x,z.x,a.y,z.y);
    }else *d=reinterpret_cast<const uint4*>(r)[i&1];
    if(i<4096)*reinterpret_cast<uint32_t*>(dst+slip::bid(i))=b[slip::source(i)];
}
__global__ void __launch_bounds__(128)
slip_rows(const tpow_embed_v4::EmbedInput* input,uint4* dst,unsigned skip) {
    __shared__ uint32_t words[1024];
    const unsigned i=blockIdx.x*128+threadIdx.x, q=skip*32+i;
    uint32_t w[8]{};
    if(q<input->blocks) {
        tpow::prg_block_mid(input->mid,input->first+q,w);
        #pragma unroll
        for(auto& v:w) v=tpow::bswap32(v);
    }
    #pragma unroll
    for(unsigned j=0;j<8;j++)
        words[slip::sm(slip::pack(threadIdx.x,j))]=w[j];
    __syncthreads();
    #pragma unroll
    for(unsigned h=0;h<2;h++) {
        unsigned o=(h*128+threadIdx.x)*4;
        dst[blockIdx.x*256+h*128+threadIdx.x]=make_uint4(words[slip::sm(o)],words[slip::sm(o+1)],words[slip::sm(o+2)],words[slip::sm(o+3)]);
    }
}
// The rolling first product also performs generic
// shared loads from the packet beside the two large operands. Protect
// those reads before the producer rearms this slot on any peer.
template<int M,int N>
__device__ __forceinline__ void slip_release(unsigned peers,unsigned s) {
    const unsigned t=threadIdx.x,rank=blockIdx.x%(M*N);
    asm volatile("fence.proxy.async.shared::cta;":::"memory");
    if(t>=32) {
        asm volatile("barrier.arrive %0, 384;"::"r"(6+s):"memory");
        return;
    }
    asm volatile("barrier.sync %0, 384;"::"r"(6+s):"memory");
    if(t<M*N && (t%M==rank%M || t/M==rank/M))
        asm volatile("mbarrier.arrive.shared::cluster.b64 _, [%0];"::"r"(peers+8*s):"memory");
}
__device__ __forceinline__ void slip_expand(uint32_t* v,unsigned sm,uint4 a){
#if defined(CUTE_ARCH_MMA_SM90A_ENABLED)
    using namespace cute::SM90::GMMA;
    const uint64_t w=wire::descriptor_high<32>()|(1ull<<16)|(sm/16);
    MMA_64x16x32_S32S8S8_RS_TN_SATURATE::fma(
        a.x,a.y,a.z,a.w,w,v[0],v[1],v[2],v[3],v[4],v[5],v[6],v[7],ScaleOut::Zero);
    cute::warpgroup_commit_batch();
#endif
}

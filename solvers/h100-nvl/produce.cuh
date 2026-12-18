// Packing preserves signed values and uses the already scaled L0 bias.
__global__ void stripe_weights(const int8_t* src,const uint32_t* b,uint4* dst,uint2* bp) {
    unsigned i=blockIdx.x*256+threadIdx.x;
    const auto* w=reinterpret_cast<const uint32_t*>(src);
    dst[i]=make_uint4(w[strips::word(i,0)],w[strips::word(i,1)],
                      w[strips::word(i,2)],w[strips::word(i,3)]);
    if(i<strips::b_count)
        bp[i]=make_uint2(b[strips::bias(i,0)],b[strips::bias(i,1)]);
}

__global__ void __launch_bounds__(128)
stripe_rows(const tpow_embed_v4::EmbedInput* input,uint4* dst,unsigned skip) {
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
        words[strips::sm(strips::pack(threadIdx.x,j))]=w[j];
    __syncthreads();
    #pragma unroll
    for(unsigned h=0;h<2;h++) {
        unsigned o=(h*128+threadIdx.x)*4;
        dst[blockIdx.x*256+h*128+threadIdx.x]=make_uint4(words[strips::sm(o)],words[strips::sm(o+1)],words[strips::sm(o+2)],words[strips::sm(o+3)]);
    }
}

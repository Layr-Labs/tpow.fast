// The unchanged digest consumes exactly 128 packed words for each unit.
// For T divisible by 128, the fragment column is constant across the loop.
// Load its two biases once per producer and avoid a shared bias array.
template<int T, int Units, int Unroll>
__global__ void __launch_bounds__(T)
stripe_digest(tpow::DigestMidstate mid, uint64_t first_unit, uint32_t units,
              const uint32_t* __restrict__ part, const uint32_t* __restrict__ b5,
              uint8_t* __restrict__ out) {
    static_assert(T % 128 == 0 && Units <= T);
    extern __shared__ __align__(16) uint32_t sy[][132];
    unsigned tid = threadIdx.x, f = tid % 128, lane = f & 31;
    const unsigned col = (f >> 5) * 8 + (lane & 3) * 2;
    const uint2 b = reinterpret_cast<const uint2*>(b5)[col/2];
    const unsigned u0 = blockIdx.x * Units, n = units - u0 < Units ? units-u0 : Units;
    const uint4* src = reinterpret_cast<const uint4*>(part) + size_t(u0)*128;
    const unsigned j = (lane >> 2)*16 + col/2;
    #pragma unroll Unroll
    for (unsigned u = tid/128; u < n; u += T/128) {
        const uint4 v = src[u*128+f];
        auto* y = reinterpret_cast<uint16_t*>(&sy[u][0]);
        y[j] = uint16_t(__byte_perm(v.x*tpow::Q_MUL + b.x, v.y*tpow::Q_MUL + b.y, 0x0073));
        y[j+128] = uint16_t(__byte_perm(v.z*tpow::Q_MUL + b.x, v.w*tpow::Q_MUL + b.y, 0x0073));
    }
    __syncthreads();
    if (tid < n) {
        alignas(16) uint8_t dig[16];
        tpow::unit_digest_512_mid(mid, first_unit + u0 + tid, &sy[tid][0], dig);
        reinterpret_cast<uint4*>(out)[u0+tid] = *reinterpret_cast<const uint4*>(dig);
    }
}

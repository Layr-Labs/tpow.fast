#pragma once

// Layers here are zero-based hidden layers. The four passes visit column
// bases 0, 4, 12, 8. Each pair of K128 inputs occupies eight SW32 planes.
__host__ __device__ constexpr unsigned halfstrip_weight_plane(
        unsigned layer, unsigned col, unsigned plane) {
    const unsigned i = plane / 8;
    const unsigned slot = plane % 8;
    const bool last_strip = col / 4 == 2;
    const bool alternate = layer < 3 && last_strip && i < 8;
    // Normally GGDDGGDD, with GDGDGDGD in the short first half of pass 3.
    const unsigned j = alternate ? slot / 2 : 2 * (slot / 4) + slot % 2;
    if (slot & (alternate ? 1u : 2u)) {
        const unsigned owner = (col + i) % 4;
        const unsigned block = 8 + owner + 4 * (i / 8);
        return 8 * block + 4 * ((i / 4) % 2) + j;
    }
    const bool reverse = col >= 4 && col < 12;
    return 4 * (i ^ (reverse ? 14u : 0u)) + j;
}

// Launch dim3(4096,4) x 256 after channel ordering. The source biases
// already include the accumulator correction and requantization multiplier.
__global__ void __launch_bounds__(256)
halfstrip_pack(const int8_t* __restrict__ raw_w, const uint32_t* __restrict__ raw_b,
               const uint16_t* __restrict__ perm, int8_t* __restrict__ weights,
               uint32_t* __restrict__ bias) {
    __shared__ __align__(16) uint8_t row[4096];
    const unsigned layer = blockIdx.y, t = blockIdx.x, tid = threadIdx.x;
    const unsigned col = t / 256;
    const unsigned src = layer * 4096 + perm[layer * 4096 + t];
    reinterpret_cast<uint4*>(row)[tid] =
        reinterpret_cast<const uint4*>(raw_w + src * 4096)[tid];
    if (tid == 0) bias[layer * 4096 + t] = raw_b[src];
    __syncthreads();

    const unsigned plane = tid / 2;
    const unsigned offset = 16 * (tid % 2);
    const unsigned k = 32 * halfstrip_weight_plane(layer, col, plane) + offset;
    uint32_t words[4] = {};
    #pragma unroll
    for (unsigned b = 0; b < 16; ++b) {
        const unsigned logical = wire::logical(k + b);
        const unsigned input = layer ? perm[(layer - 1) * 4096 + logical] : logical;
        words[b / 4] |= uint32_t(row[input]) << (8 * (b % 4));
    }
    const unsigned dst = ((layer * 16 + col) * 128 + plane) * 8192
                       + wire::panel_byte<32>(t % 256, offset);
    *reinterpret_cast<uint4*>(weights + dst) =
        make_uint4(words[0], words[1], words[2], words[3]);
}

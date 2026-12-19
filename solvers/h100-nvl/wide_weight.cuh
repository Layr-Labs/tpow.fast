#pragma once

// Launch dim3(4128, 4) with 256 threads after the original model repack.
// Reuse its ordered, offset-corrected biases and keep both weight layouts.
// One CTA first reads a complete canonical row, then publishes 128 K32 planes.
__global__ void __launch_bounds__(256)
wide_pack_kernel(const int8_t* __restrict__ raw_w, const int8_t* __restrict__ w5,
                 const uint16_t* __restrict__ perm, int8_t* __restrict__ wide_w,
                 uint2* __restrict__ wide_w5) {
    const unsigned layer = blockIdx.y;
    const unsigned t = blockIdx.x;
    const bool head = t >= 4096u;
    if (head && layer != 0u) return;
    const unsigned tid = threadIdx.x;
    const unsigned row = head ? t - 4096u : perm[4096u * layer + t];
    const int8_t* src = head ? w5 : raw_w + (layer << 24);
    __shared__ __align__(16) uint8_t line[4096];
    reinterpret_cast<uint4*>(line)[tid] =
        reinterpret_cast<const uint4*>(src + 4096u * row)[tid];
    __syncthreads();

    // The two row fragments in a packed activation exchange positions with
    // the two column pairs. RS word j consumes ordered bytes 2j+{0,1,8,9}
    // of this 16-channel half. W1's input order and W5's output order are natural.
    const unsigned input = head ? 4u : layer;
    uint32_t words[4];
    #pragma unroll
    for (unsigned j = 0; j < 4; ++j) {
        uint32_t word = 0;
        #pragma unroll
        for (unsigned b = 0; b < 4; ++b) {
            unsigned k = tid * 16u + 2u * j + 8u * (b >> 1) + (b & 1u);
            if (input) k = perm[4096u * (input - 1u) + k];
            word |= uint32_t(line[k]) << (8u * b);
        }
        words[j] = word;
    }

    // Eight 416-channel tiles followed by two 384-channel tiles. Each
    // 32-output W5 plane is indexed by the absolute input K32 coordinate.
    const unsigned start = head ? 0u : t < 3328u ? (t / 416u) * 416u :
                           t < 3712u ? 3328u : 3712u;
    const unsigned width = head ? 32u : t < 3328u ? 416u : 384u;
    const unsigned r = head ? row : t - start;
    const unsigned z = 4096u * start + 32u * ((tid >> 1) * width + r) + 16u * (tid & 1u);
    const unsigned offset = z ^ ((z >> 3) & 16u);
    int8_t* dst = head ? reinterpret_cast<int8_t*>(wide_w5) : wide_w + (layer << 24);
    *reinterpret_cast<uint4*>(dst + offset) =
        make_uint4(words[0], words[1], words[2], words[3]);
}

#pragma once

#ifdef __CUDACC__
#define BIAS_HD __host__ __device__
#else
#define BIAS_HD
#endif

namespace bias_vectors {
// The two N8 pairs for lane l share a 16-byte address. In one N16
// group, [pair:1, lane:2, word:1] becomes [lane:2, pair:1, word:1].
// The low bit still holds the pre-existing reversal inside a pair.
BIAS_HD constexpr unsigned scatter(unsigned channel) {
    return (channel & ~15u) | ((channel & 6u) << 1) |
           ((channel & 8u) >> 2) | (channel & 1u);
}

// For even j, the next pair is the upper half of the same vector.
BIAS_HD constexpr unsigned pair_word(unsigned j, unsigned lane) {
    return (j & ~1u) * 8u + lane * 4u + (j & 1u) * 2u;
}

constexpr bool valid() {
    bool seen[256]{};
    for (unsigned j = 0; j < 32; ++j) {
        for (unsigned l = 0; l < 4; ++l) {
            unsigned w = pair_word(j, l);
            if ((w & 3u) != 2u * (j & 1u) || w + 1 >= 256u) return false;
            for (unsigned b = 0; b < 2; ++b) {
                if (scatter(j * 8 + l * 2 + b) != w + b || seen[w + b]) return false;
                seen[w + b] = true;
            }
        }
    }
    return true;
}
static_assert(valid());
} // namespace bias_vectors
#undef BIAS_HD

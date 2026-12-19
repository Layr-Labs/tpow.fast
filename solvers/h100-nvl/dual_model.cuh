#pragma once

#include "amx.h"
#include "tpow_device.cuh"

namespace amx {
constexpr uint32_t kHiddenOffset = 1376256;

// One warp generates a stripe of 32 consecutive output channels. The same
// eight words go to the canonical GPU row and the CPU's VNNI panel.
TPOW_HD void expand_block(const tpow::PrgMidstate& mw, const tpow::PrgMidstate& mb,
                          unsigned index, unsigned stripes, unsigned blocks, unsigned out,
                          uint32_t offset, uint32_t* weights, uint32_t* bias,
                          uint32_t* packed, uint32_t* cpu_bias) {
    uint32_t words[8];
    if (index < blocks) {
        const unsigned lane = index % 32;
        const unsigned tile = index / 32;
        const unsigned row = tile / stripes * 32 + lane;
        const unsigned counter = row * stripes + tile % stripes;
        tpow::prg_block_mid(mw, counter, words);
        const unsigned base = (tile / 2) * 512 + (lane / 16) * 256 +
                              (tile % 2) * 128 + lane % 16;
        TPOW_UNROLL
        for (int i = 0; i < 8; ++i) {
            words[i] = tpow::bswap32(words[i]);
            packed[base + i * 16] = words[i];
        }
        // Each counter owns an aligned 32-byte interval.
#if defined(__CUDA_ARCH__)
        auto* dst = reinterpret_cast<uint4*>(weights + counter * 8);
        dst[0] = make_uint4(words[0], words[1], words[2], words[3]);
        dst[1] = make_uint4(words[4], words[5], words[6], words[7]);
#else
        for (int i = 0; i < 8; ++i) weights[counter * 8 + i] = words[i];
#endif
    } else if (index - blocks < out / 8) {
        const unsigned counter = index - blocks;
        tpow::prg_block_mid(mb, counter, words);
        TPOW_UNROLL
        for (int i = 0; i < 8; ++i) {
            const uint32_t b = tpow::bswap32(words[i]) * tpow::Q_MUL;
            cpu_bias[counter * 8 + i] = b;
            bias[counter * 8 + i] = b - offset * tpow::Q_MUL;
        }
    }
}
} // namespace amx

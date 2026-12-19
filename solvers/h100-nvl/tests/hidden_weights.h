#pragma once
#include "../dual_model.cuh"
#include <algorithm>
#include <cstring>
#include <vector>

using Bytes = std::vector<uint8_t>;

inline Bytes weights(const tpow::SeedWords& seed, unsigned layer) {
    constexpr unsigned n = amx::width;
    const auto mid = tpow::make_prg_midstate(seed, tpow::stream_w(layer));
    Bytes data(n * n);
    for (unsigned i = 0; i < n * n / 32; ++i) {
        uint32_t words[8];
        tpow::prg_block_mid(mid, i, words);
        for (auto& w : words) w = tpow::bswap32(w);
        std::memcpy(data.data() + 32 * i, words, 32);
    }
    return data;
}

inline Bytes transpose(Bytes data) {
    constexpr unsigned n = amx::width;
    for (unsigned i = 0; i < n; ++i)
        for (unsigned j = 0; j < i; ++j)
            std::swap(data[i * n + j], data[j * n + i]);
    return data;
}

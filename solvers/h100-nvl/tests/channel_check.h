#pragma once
#include "accumulator.h"
#include "../wire_layout.h"
#include <array>
#include <cstddef>
#include <cstring>

// Evaluate all 16 rows of the published unit 0. For the accumulator trace,
// use the first main band's iteration 0, including reversed K halves on L4.
inline void check_order(const uint8_t seed[32],
                        const std::array<std::array<unsigned, amx::width>, 4>& order,
                        bool measure) {
    constexpr std::size_t rows = 16;
    const auto sw = tpow::seed_words(seed);
    const auto mx = tpow::make_prg_midstate(sw, tpow::STREAM_X);
    std::vector<int8_t> x(rows * amx::in_width(0));
    for (unsigned i = 0; i < x.size()/32; ++i) {
        uint32_t words[8];
        tpow::prg_block_mid(mx, i, words);
        for (auto& word : words) word = tpow::bswap32(word);
        std::memcpy(&x[i*32], words, 32);
    }

    for (unsigned l = 0; l < 6; ++l) {
        const unsigned in = amx::in_width(l), out = amx::out_width(l);
        const unsigned blocks = out * (in / 32);
        const bool hidden = l >= 1 && l <= 4;
        const uint32_t offset = hidden ? amx::kHiddenOffset : 0;
        const auto mw = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        const auto mb = tpow::make_prg_midstate(sw, tpow::stream_b(l));
        std::vector<uint32_t> w32(blocks * 8), bias(out), packed(w32.size()), host_bias(out);
        for (unsigned i = 0; i < blocks + out / 8; ++i)
            amx::expand_block(mw, mb, i, in / 32, blocks, out, offset,
                              w32.data(), bias.data(), packed.data(), host_bias.data());
        const auto* w = reinterpret_cast<const int8_t*>(w32.data());
        std::vector<int8_t> y(rows * out), packed_x(rows * in), packed_w(in);
        std::vector<switching::Step> trace;
        if (hidden && measure) trace.reserve(rows * out * (in / 32));
        auto logical = [=](unsigned i) {
            return hidden ? wire::logical(i ^ (l == 4 ? 128u : 0u)) : i;
        };
        for (unsigned r = 0; r < rows; ++r)
            for (unsigned i = 0; i < in; ++i)
                packed_x[r*in + i] = x[r*in + logical(i)];
        for (unsigned p = 0; p < out; ++p) {
            const unsigned row = hidden ? order[l-1][p] : p;
            for (unsigned i = 0; i < in; ++i) {
                unsigned k = logical(i);
                packed_w[i] = w[row*in + (l >= 2 ? order[l-2][k] : k)];
            }
            for (unsigned r = 0; r < rows; ++r) {
                int32_t sum = 0;
                for (unsigned k = 0; k < in; k += 32) {
                    const uint32_t before = uint32_t(sum);
                    for (unsigned j = 0; j < 32; ++j)
                        sum += packed_w[k+j] * packed_x[r*in+k+j];
                    if (hidden && measure) trace.push_back({before, uint32_t(sum)});
                }
                y[r*out+p] = int8_t(((uint32_t(sum) + offset) * tpow::Q_MUL + bias[row]) >> 24);
            }
        }
        if (hidden && measure) switching::report(l, trace);
        x.swap(y);
    }
    uint8_t digest[16];
    tpow::unit_digest(seed, 0, x.data(), unsigned(x.size()), digest);
    constexpr uint8_t kat[16] = {
        0x76, 0x94, 0x0d, 0x52, 0xe4, 0xc2, 0xde, 0xe6,
        0x22, 0x32, 0xba, 0x4f, 0x78, 0x24, 0x91, 0xb6};
    assert(std::memcmp(digest, kat, sizeof(kat)) == 0);
}

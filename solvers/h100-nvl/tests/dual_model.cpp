#include "../dual_model.cuh"

#include <array>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <vector>

#ifdef TEST_METAL
void check_metal(const uint8_t seed[32], unsigned layer, const uint32_t* weights,
                 const uint32_t* bias, const uint32_t* packed, const uint32_t* cpu_bias);
void metal_digests(const uint8_t seed[32], uint64_t first, unsigned count, uint8_t* result);
#endif

namespace {
constexpr uint32_t guard = 0xa5a5a5a5u;

[[noreturn]] void fail(const char* what, unsigned layer, uint64_t index) {
    std::fprintf(stderr, "%s layer=%u index=%llu\n", what, layer, (unsigned long long)index);
    std::exit(1);
}

// Byte-oriented SHA with standard padding, independent of the PRG midstate.
std::array<uint8_t, 32> reference(const uint8_t seed[32], uint32_t stream, uint64_t counter) {
    tpow::Sha256 sha;
    sha.init();
    sha.update(reinterpret_cast<const uint8_t*>("tpow/v1P"), 8);
    sha.update(seed, 32);
    for (unsigned i = 0; i < 4; ++i) sha.put(uint8_t(stream >> (8 * i)));
    for (unsigned i = 0; i < 8; ++i) sha.put(uint8_t(counter >> (8 * i)));
    std::array<uint8_t, 32> bytes;
    sha.final(bytes.data());
    return bytes;
}

void check_model(const uint8_t seed[32], amx::Model* model) {
    auto sw = tpow::seed_words(seed);
    for (unsigned l = 0; l < 6; ++l) {
        const unsigned in = amx::in_width(l), out = amx::out_width(l);
        const unsigned stripes = in / 32, blocks = out * stripes, words = blocks * 8;
        std::vector<uint32_t> w(words + 1, guard), b(out + 1, guard);
        std::vector<uint32_t> packed(words + 1, guard), cpu_bias(out + 1, guard);
        auto mw = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        auto mb = tpow::make_prg_midstate(sw, tpow::stream_b(l));
        const uint32_t offset = (l >= 1 && l <= 4) ? amx::kHiddenOffset : 0;
        const unsigned threads = (blocks + out / 8 + 255) / 256 * 256;
        for (unsigned i = 0; i < threads; ++i)
            amx::expand_block(mw, mb, i, stripes, blocks, out, offset,
                              w.data(), b.data(), packed.data(), cpu_bias.data());

        std::vector<uint32_t> linear(words + 1, guard), linear_bias(out + 1, guard);
        for (unsigned i = 0; i < threads; ++i)
            amx::expand_block(mw, mb, i, stripes, blocks, out, offset,
                              linear.data(), linear_bias.data(), nullptr, nullptr);
        if (linear != w || linear_bias != b) fail("GPU-only expansion", l, threads);

        // Read in canonical order after the last store. Decode VNNI by panel,
        // output half, K word and column, independent of the writer's warp index.
        for (unsigned c = 0; c < blocks; ++c) {
            const auto bytes = reference(seed, tpow::stream_w(l), c);
            if (std::memcmp(w.data() + 8 * c, bytes.data(), 32)) fail("canonical", l, c);
            const unsigned row = c / stripes;
            for (unsigned i = 0; i < 8; ++i) {
                unsigned k = (c % stripes) * 8 + i;
                unsigned pos = (row / 32) * (in * 8) + (k / 16) * 512 +
                               (row % 32 / 16) * 256 + (k % 16) * 16 + row % 16;
                if (std::memcmp(&packed[pos], bytes.data() + 4 * i, 4)) fail("VNNI", l, pos);
            }
        }
        for (unsigned c = 0; c < out / 8; ++c) {
            const auto bytes = reference(seed, tpow::stream_b(l), c);
            for (unsigned i = 0; i < 8; ++i) {
                uint32_t raw;
                std::memcpy(&raw, bytes.data() + 4 * i, 4);
                unsigned j = 8 * c + i;
                if (cpu_bias[j] != raw * tpow::Q_MUL || b[j] != (raw - offset) * tpow::Q_MUL)
                    fail("bias", l, j);
            }
        }
        if (w.back() != guard || packed.back() != guard || b.back() != guard || cpu_bias.back() != guard)
            fail("guard", l, threads);
        if (model) {
            std::memcpy(model->w + amx::start(l), packed.data(), words * sizeof(uint32_t));
            std::memcpy(model->b + l * amx::width, cpu_bias.data(), out * sizeof(uint32_t));
        }
#ifdef TEST_METAL
        check_metal(seed, l, w.data(), b.data(), packed.data(), cpu_bias.data());
#endif
    }
}

void check_ranges(const uint8_t seed[32], const amx::Model* model) {
    // Public KAT followed by two odd-length ranges from the Rust tpow-kat binary.
    struct Range { uint64_t first; unsigned count; const char* hex; };
    const Range ranges[] = {
        {0, 1, "76940d52e4c2dee62232ba4f782491b6"},
        {(1ull << 40) - 1, 3, "1fbde783281bb7dd72c57fc27954e645"
                              "ed42cc1266050c5ae1f5157b816645d6"
                              "c046c42071510db80d7efe18bd2bd0ba"},
        {(1ull << 59) - 3, 3, "3f911247a7ce2ca3832d5962c75501f1"
                              "7754731f47b188fbf6ad3c223bbc3bdd"
                              "ae868ff5fad6a3f8b596d8f75e4a562c"}
    };
    if (!amx::supported() || !amx::configure(amx::defaults)) fail("configure", 0, 0);
    for (auto r : ranges) {
        if (amx::run(model, seed, r.first + r.count, r.count, amx::Mode::exact) != r.count)
            fail("AMX run", 0, r.first);
        auto* got = amx::suffix(r.count);
        char text[97]{};
        for (unsigned i = 0; i < 16 * r.count; ++i)
            std::snprintf(text + 2 * i, 3, "%02x", got[i]);
        if (std::strcmp(text, r.hex)) fail("AMX digest", 5, r.first);
#ifdef TEST_METAL
        uint8_t gpu[48];
        metal_digests(seed, r.first, r.count, gpu);
        if (std::memcmp(gpu, got, r.count * 16)) fail("Metal digest", 5, r.first);
#endif
        std::printf("ok first=%llu count=%u\n", (unsigned long long)r.first, r.count);
    }
}
} // namespace

int main() {
    auto model = std::make_unique<amx::Model>();
    for (unsigned s = 0; s < 3; ++s) {
        uint8_t seed[32];
        for (unsigned i = 0; i < 32; ++i) seed[i] = uint8_t(i + 17 * s);
        check_model(seed, s == 0 ? model.get() : nullptr);
        std::printf("ok seed=%u all six layers, GPU-only and mirrored weights and biases\n", s);
        if (s == 0) check_ranges(seed, model.get());
    }
}

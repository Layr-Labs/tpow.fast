// Standalone CPU check for the four groups of the opening conversion.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <initializer_list>
#include <cstdint>
#include <cstdio>

// Compare the wide suffix of a split bias view with the plain
// 256-channel block. Each new view keeps both members of a pair.
template<unsigned Base, unsigned Layer>
static void check_split_strip() {
    using namespace tpow_schedule;
    unsigned reads = 0;
    for (unsigned swap = 0; swap < 2; ++swap) {
        uint32_t standard[4096] = {}, mixed[4096] = {};
        for (unsigned i = 0; i < 4096; ++i) {
            const unsigned k = i ^ swap;
            const unsigned target = Layer == 3 ? l3_bias_index(k)
                                  : Layer == 1 ? open_bias_index(k) : head_bias_index(k);
            assert(target/16 == k/16 && !mixed[target] && ((target^k)&1u)==0);
            standard[k] = mixed[target] = 0x9e3779b1u * (i + 1);
        }
        for (unsigned col = 0; col < 4096; col += 256) {
            for (unsigned t = 0; t < 4; ++t) {
                for (unsigned p = 0; p < 32; ++p) {
                    const unsigned orig = p*8 + 2*t;
                    const unsigned src = p < Base ? orig : paired_bias_offset(p,t);
                    assert((src & 1u) == 0u && src < 256);
                    if (p >= Base) {
                        unsigned base = (p & ~1u)*8 + 4*t;
                        assert((base & 3u)==0 && src==base+2*(p&1u));
                    }
                    for (unsigned i = 0; i < 2; ++i) {
                        const unsigned k = i^swap;
                        assert(mixed[col+src+k]==standard[col+orig+k]);
                        if (p < (Layer == 4 ? 6u : 10u)) assert(src==orig);
                        if constexpr (Layer == 3) {
                            for (unsigned keep : {2u,6u,10u}) {
                                // Prefix from persistent pairs, followed by
                                // scalar pairs until the vector boundary.
                                const unsigned actual = p < keep ? orig :
                                    p < Base ? orig : (p & ~1u)*8 + 4*t + 2*(p&1u);
                                assert(mixed[col+actual+k]==standard[col+orig+k]);
                            }
                        }
                        ++reads;
                    }
                }
            }
        }
    }
    assert(reads==8192);
    std::printf("%s suffix from %u, %u comparisons OK\n", Layer == 1 ? "Opening" : Layer == 3 ? "Third layer" : "Projection",Base,reads);
}

// Model all possible split points. Changing accumulator starts in
// the second half must not affect the bytes already committed.
static void check_store_order() {
    unsigned writes = 0;
    for (unsigned cut = 0; cut < 8; ++cut) {
        for (unsigned tid = 0; tid < 384u; ++tid) {
            uint32_t values[128];
            unsigned char committed[128] = {};
            unsigned char counts[128] = {};
            unsigned stores = 0;
            auto sample = [&](unsigned i) {
                return (128u * tid + i) * 0x4c957f2du + 0xd192ed03u;
            };
            for (unsigned i = 0; i < 128; ++i) values[i] = sample(i);
            for (unsigned g = 0; g < 4; ++g) {
                unsigned char packed[2][16] = {};
                for (unsigned i = 0; i < 32; ++i)
                    packed[(i>>1)&1u][(i/4)*2u+(i&1u)] =
                        static_cast<unsigned char>(values[32*g+i] >> 24);
                auto store = [&](unsigned half) {
                    assert(stores == 2*g + half);
                    ++stores;
                    ++writes;
                    for (unsigned byte = 0; byte < 16; ++byte) {
                        unsigned i = 32*g + 4*(byte>>1) + 2*half + (byte&1);
                        ++counts[i];
                        committed[i] = packed[half][byte];
                    }
                };
                for (unsigned j = 0; j < 8; ++j) {
                    if (g >= 2 && j == cut) store(0);
                    for (unsigned k = 0; k < 4; ++k)
                        values[32*g+4*j+k] = TPOW_KOFFSET;
                }
                if (g < 2) store(0);
                store(1);
            }
            assert(stores == 8);
            for (unsigned i = 0; i < 128; ++i) {
                assert(counts[i] == 1 && committed[i] == (sample(i) >> 24));
                assert(values[i] == TPOW_KOFFSET);
            }
        }
    }
    assert(writes == 24576u);
    std::printf("Split reset OK for %u stores\n",writes);
}

int main() {
    check_store_order();
    using namespace tpow_schedule;
    check_split_strip<tpow_schedule::kHeadPairsBase,4>();
    check_split_strip<tpow_schedule::kOpenPairsBase,1>();
    check_split_strip<tpow_schedule::kL3PairsBase,3>();
    // Compare every lane of a packed four-word load and every preloaded
    // pair against the existing original layout after the register swap.
    unsigned reads = 0;
    for (unsigned swap = 0; swap < 2; ++swap) {
        uint32_t standard[4096] = {}, paired[4096] = {};
        bool used[4096] = {};
        for (unsigned i = 0; i < 4096; ++i) {
            unsigned k = i ^ swap;
            unsigned dest = paired_bias_index(k);
            assert(dest / 16 == k / 16 && (dest & 1u) == (k & 1u));
            assert(!used[dest]);
            used[dest] = true;
            standard[k] = paired[dest] = 0x9e3779b1u * (i + 1);
        }
        for (unsigned col = 0; col < 4096; col += 256) {
            for (unsigned lane = 0; lane < 4; ++lane) {
                for (unsigned pair = 0; pair < 32; ++pair) {
                    const unsigned off = pair * 8 + lane * 2;
                    const unsigned wide = pair / 2 * 16 + lane * 4;
                    assert(wide % 4 == 0 && wide + 4 <= 256);
                    for (unsigned i = 0; i < 2; ++i) {
                        unsigned b = i ^ swap;
                        uint32_t value = standard[col + off + b];
                        assert(paired[col + wide + (pair & 1u)*2 + b] == value);
                        assert(paired_bias_offset(pair, lane) == paired_bias_index(off));
                        assert(paired[col + paired_bias_offset(pair, lane) + b] == value);
                        ++reads;
                    }
                }
            }
        }
    }
    std::printf("Paired bias views OK for %u comparisons with and without swap\n", reads);
    // The projected LOP3 reset is an identity on the third bit
    // input, since blockDim.y == 1 in every opening launch.
    for (unsigned lut : {0x26u, 0x62u})
        for (unsigned a = 0; a < 2; ++a)
            for (unsigned c = 0; c < 2; ++c)
                assert(((lut >> (4*a + c)) & 1u) == c);

    // Each group of sixteen has one shared vector followed by
    // three groups of four independent starts. A LOP3 must be
    // correct for every A when B (the shared start) equals C.
    for (unsigned lut : {0x8au, 0x8cu})
        for (unsigned a = 0; a < 2; ++a)
            for (unsigned c = 0; c < 2; ++c)
                assert(((lut >> (4*a + 3*c)) & 1u) == c);
    auto logic = [](unsigned lut, uint32_t a, uint32_t b, uint32_t c) {
        uint32_t y = 0;
        for (unsigned i = 0; i < 32; ++i) {
            unsigned k = ((a >> i & 1u) << 2) | ((b >> i & 1u) << 1) | (c >> i & 1u);
            y |= ((lut >> k) & 1u) << i;
        }
        return y;
    };
    unsigned checked = 0;
    for (uint32_t start : {uint32_t(TPOW_KOFFSET),0u,~0u,0x80000000u,0x55555555u}) {
        for (unsigned tid = 0; tid < 384u; ++tid) {
            uint32_t next[128] = {};
            unsigned writes[128] = {}, uses[128] = {};
            auto put = [&](unsigned at, uint32_t word) {
                assert(at < 128 && !writes[at] && word == start);
                next[at] = word;
                ++writes[at];
                ++checked;
            };
            for (unsigned g = 0; g < 4; ++g) {
                for (unsigned j = 0; j < 8; ++j) {
                    const unsigned at = 32*g + 4*j;
                    if (at % 16 == 0) {
                        for (unsigned k = 0; k < 4; ++k) put(at+k,start);
                    } else {
                        unsigned base = 32*g + 4*(j & 4);
                        unsigned src = base + (j & 3);
                        assert(src == (at & ~15u) + ((at/4) & 3u));
                        assert(src < at && writes[base] && writes[src] && !uses[src]);
                        ++uses[src];
                        for (unsigned i = 0; i < 2; ++i) {
                            unsigned arbitrary = (2*tid+i)*0x9e3779b1u;
                            unsigned lut = i ? 0x8c : 0x8a;
                            put(at+2*i,start);
                            put(at+2*i+1,logic(lut,arbitrary,next[src],start));
                            assert(logic(lut,next[base],next[src],start) == start);
                        }
                    }
                }
            }
            for (unsigned i = 0; i < 128; ++i) {
                assert(next[i] == start && writes[i] == 1);
                assert(uses[i] == unsigned(i % 16 > 0 && i % 16 < 4));
            }
        }
    }
    std::printf("Broadcast starts OK for %u words\n", checked);

    // Check each possible prefetch depth with an independent scalar
    // bias and offset. Every input to a store must already be loaded.
    unsigned results = 0;
    // Test the earlier and final placements plus intermediate depths.
    for (unsigned split = 24; split <= 32; split += 2) {
        for (unsigned initial = 8; initial <= 16; ++initial) {
            for (unsigned swap = 0; swap < 2; ++swap) {
                for (unsigned tid = 0; tid < 384; ++tid) {
                    unsigned lane = tid & 3;
                    unsigned loaded[32] = {};
                    uint32_t cached[32][2] = {};
                    auto load = [&](unsigned j) {
                        assert(j < 32 && !loaded[j]);
                        ++loaded[j];
                        for (unsigned k = 0; k < 2; ++k)
                            cached[j][k] = (j*8 + lane*2 + (k^swap)) * 0x8da6b343u
                                           - uint32_t(TPOW_KOFFSET) * 0x9e3779b1u;
                    };
                    for (unsigned j = 0; j < initial; ++j) load(j);
                    for (unsigned j = initial; j < 16; ++j) load(j);
                    for (unsigned g = 0; g < 4; ++g) {
                        for (unsigned i = 0; i < 2; ++i) {
                            for (unsigned j = 0; j < 8; ++j) {
                                unsigned q = 8*g + j;
                                assert(loaded[q] == 1);
                                for (unsigned k = 0; k < 2; ++k) {
                                    unsigned idx = 32*g + 4*j + 2*i + k;
                                    unsigned col = 64*g + 8*j + 2*lane + k;
                                    uint32_t c = ((128*tid + idx)*0x312df62du & 0x7ffffffu)
                                                 - (1u << 26);
                                    uint32_t actual = (c + TPOW_KOFFSET) * 0x9e3779b1u +
                                                      cached[q][k ^ swap];
                                    assert(actual == c * 0x9e3779b1u + col * 0x8da6b343u);
                                    ++results;
                                }
                            }
                        }
                        if (g == 0) {
                            for (unsigned j = 16; j < split; ++j) load(j);
                        } else if (g == 1) {
                            for (unsigned j = split; j < 32; ++j) load(j);
                        }
                        // Pair j is present exactly once by the first
                        // store if it is in the leading request group.
                        for (unsigned j = 0; j < 32; ++j)
                            assert(loaded[j] == unsigned(g != 0 || j < split));
                    }
                    for (unsigned n : loaded) assert(n == 1);
                }
            }
        }
    }
    assert(results == 5u * 884736u);
    std::printf("Quarter bias prefetch OK for %u results\n", results);
    unsigned count = 0;
    for (unsigned homed : {0u, 1u}) {
        for (unsigned mask : {1u, 3u, 7u, 15u}) {
            bool output[192][256] = {};
            uint32_t lanes[4][12] = {};
            for (unsigned tid = 0; tid < 384; ++tid) {
                unsigned wg = tid >> 7, lane = tid & 3u;
                unsigned r = (tid % 128) / 32 * 16 + (tid & 31u) / 4;
                unsigned vec = wire::xvec<64>(r, lane);
                unsigned resets[128] = {};
                for (unsigned g = 0; g < 4; ++g) {
                    for (unsigned j = 0; j < 8; ++j) {
                        const unsigned k = 32*g + 4*j;
                        if (!(j & mask))
                            for (unsigned p = 0; p < 4; ++p) ++resets[k+p];
                        for (unsigned i = 0; i < 2; ++i) {
                            if (j & mask) {
                                ++resets[k + 2*i];
                                ++resets[k + 2*i + 1];
                            }
                            for (unsigned p = 0; p < 2; ++p) {
                                unsigned row = 64*wg + r + 8*i;
                                unsigned col = 64*g + 8*j + 2*lane + p;
                                assert(row < 192 && col < 256 && !output[row][col]);
                                output[row][col] = true;
                                unsigned byte = vec + 512*i + 2*j + p;
                                unsigned perm = wire::packed(col & 63);
                                unsigned ref = wire::xvec<64>(row % 64, perm / 16) + perm % 16;
                                if (homed) {
                                    // Compare the page number inside the group separately.
                                    assert(2*wg + (g&1) == 2*(row/64) + (col/64)%2);
                                    assert(16384*(g/2) + byte == 16384*(col/128) + ref);
                                } else {
                                    unsigned off = 8192*wg + (g/2)*kActStride + (g&1)*4096 + byte;
                                    assert(off == (col/128)*kActStride + wire::xvec<64>(row, (col%128)/64*4+perm/16) + perm%16);
                                }
                                ++count;
                            }
                        }
                    }
                    lanes[g][tid / 32] |= 1u << (tid & 31);
                }
                for (unsigned n : resets) assert(n == 1);
            }
            for (const auto& group : lanes)
                for (auto active : group) assert(active == UINT32_MAX);
        }
    }
    std::printf("Opening conversion OK, %u bytes across both layouts and refill masks\n", count);
}

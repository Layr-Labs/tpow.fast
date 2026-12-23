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

int main() {
    using namespace tpow_schedule;
    unsigned count = 0;
    for (unsigned homed : {0u, 1u}) {
        for (unsigned mask : {1u, 7u}) {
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

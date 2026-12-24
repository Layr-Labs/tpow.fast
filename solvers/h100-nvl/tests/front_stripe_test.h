// Test the production mapping, the fallback and paired 2D loads against the 3D footprint.
// With TPOW_STRIPE_VMM the source of StripeAllocation is inserted below.
#include "../schedule.cuh"
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <vector>
using tpow_schedule::FrontStripe;

#ifdef TPOW_STRIPE_VMM
using CUdeviceptr = uintptr_t;
using CUmemGenericAllocationHandle = unsigned;
struct Prop {
    int type = 0, flags = 0;
    struct { int type = 0, id = 0; } location;
};
using CUmemAllocationProp = Prop;
using CUmemAccessDesc = Prop;
enum { CUDA_SUCCESS, CU_MEM_ALLOCATION_TYPE_PINNED, CU_MEM_LOCATION_TYPE_DEVICE,
       CU_MEM_ACCESS_FLAGS_PROT_READWRITE };
static constexpr CUdeviceptr base = 1u << 28;
static unsigned call, fault, num;
static bool reserved, have[20], live[20];
static unsigned mapping[19];
static bool fail() { return ++call == fault; }
static int cuMemAddressReserve(CUdeviceptr* va, size_t bytes, size_t page, unsigned, unsigned) {
    assert(!reserved && page == (2u<<20) && bytes == page*19);
    if (fail()) return 1;
    reserved = true;
    *va = base;
    return CUDA_SUCCESS;
}
static int cuMemCreate(unsigned* v, size_t bytes, Prop* p, unsigned) {
    assert(reserved && bytes == (2u<<20) && p->type == CU_MEM_ALLOCATION_TYPE_PINNED);
    if (fail()) return 1;
    assert(num < 19);
    *v = ++num;
    assert(!have[num]);
    have[num] = true;
    return CUDA_SUCCESS;
}
static unsigned slot(CUdeviceptr va, size_t bytes) {
    assert(reserved && bytes == (2u<<20) && va >= base && (va-base) % bytes == 0);
    const auto i = (va-base) / bytes;
    assert(i < 19);
    return unsigned(i);
}
static int cuMemMap(CUdeviceptr va, size_t bytes, size_t off, unsigned h, unsigned) {
    const unsigned i = slot(va, bytes);
    assert(!off && !mapping[i] && h >= 1 && h <= 19 && have[h] && !live[h]);
    if (fail()) return 1;
    mapping[i] = h;
    live[h] = true;
    return CUDA_SUCCESS;
}
static int cuMemSetAccess(CUdeviceptr va, size_t n, Prop* p, int c) {
    assert(reserved && va == base && c == 1 && p->flags == CU_MEM_ACCESS_FLAGS_PROT_READWRITE);
    assert(n == (38u<<20) || n == (32u<<20));
    for (unsigned i = 0; i < n/(2u<<20); ++i) assert(mapping[i] && live[mapping[i]]);
    if (fail()) return 1;
    return CUDA_SUCCESS;
}
static int cuMemUnmap(CUdeviceptr va, size_t bytes) {
    const unsigned i = slot(va, bytes);
    assert(mapping[i] && live[mapping[i]]);
    if (fail()) return 1;
    live[mapping[i]] = false;
    mapping[i] = 0;
    return CUDA_SUCCESS;
}
static int cuMemRelease(unsigned h) {
    assert(h >= 1 && h <= 19 && have[h]);
    have[h] = false;
    return CUDA_SUCCESS;
}
static int cuMemAddressFree(CUdeviceptr va, size_t bytes) {
    assert(va == base && bytes == (38u<<20) && reserved);
    for (auto v : mapping) assert(!v);
    reserved = false;
    return CUDA_SUCCESS;
}
// INSERT_VMM
static void lifecycle(unsigned stop) {
    unsigned char home[19];
    for (unsigned i = 0; i < 19; ++i) home[i] = i%2;
    unsigned order[16];
    FrontStripe::group(home,order);
    call = num = 0;
    fault = stop;
    bool success;
    {
        StripeAllocation m;
        success = m.prepare() && m.clear() && m.map(order,16);
        if (success) m.va = 0;
    }
    assert(success == (stop == 0));
    for (auto b : have) assert(!b);
    if (success) {
        for (unsigned i = 0; i < 16; ++i) {
            assert(mapping[i] == 1u+order[i]);
            assert(!cuMemUnmap(base + (i<<21),2u<<20));
        }
        cuMemAddressFree(base,38u<<20);
    }
    assert(!reserved);
    for (auto b : live) assert(!b);
}
#endif

// Independently reconstruct the eight scatter destinations for a
// 32 KiB request of the five-dimensional control. The coordinate
// change must preserve the address and copy size for every phase.
static void phase_replay() {
    using tpow_schedule::OpeningPhase;
    unsigned long long tested = 0;
    for (unsigned order = 0; order < 65536; ++order) {
        const unsigned key = OpeningPhase::pack(order);
        for (unsigned p = 0; p < 32; ++p) {
            for (unsigned c = 0; c < 16; ++c) {
                unsigned lo = 0;
                for (unsigned half = 0; half < 2; ++half) {
                    const unsigned bit = ((order >> (p/2)) ^ (0x6996u >> c) ^ half) & 1u;
                    const unsigned y = OpeningPhase::y(p,c,half,key);
                    if (half == 0) lo = y;
                    else assert((lo ^ y) == 32u);
                    assert(y == (c%2)*64u + 32u*bit);
                    assert(y+32u <= 128u);
                    ++tested;
                }
            }
        }
    }
    assert(tested == 67108864ull);
    for (unsigned m = 0; m < 2; ++m) {
        const unsigned order = m*65535u;
        const unsigned key = OpeningPhase::pack(order);
        bool seen[8192]{};
        for (unsigned i = 0; i < 8192; ++i) {
            const unsigned h = i >> 12, p = (i >> 7)&31u, c = (i >> 3)&15u;
            const unsigned bit = ((order >> (p/2)) ^ (0x6996u >> c) ^ h) & 1u;
            const unsigned put = (c%2)*2+bit
                 + ((c&2u)+(i&1u))*4
                 + (((c&4u)>>1u)+((i>>1)&1u))*16
                 + (4*p+((c&8u)>>2u)+((i>>2)&1u))*64;
            const unsigned y = OpeningPhase::y(p,c,h,key);
            const unsigned z = c&2u, w = (c&4u)>>1u, v = 4*p+((c&8u)>>2u);
            const size_t addr = 128u*y + 16384u*(z+(i%2u))
                + 65536u*(w+(i/2u)%2u) + 262144u*(v+(i/4u)%2u);
            assert(addr == 4096u*put && put < 8192 && !seen[put]);
            seen[put] = true;
        }
    }
    std::puts("67108864 phase coordinates and 16384 packed 5D sectors OK");
}

int main() {
    phase_replay();
    for (unsigned m = 0; m < (1u<<19); ++m) {
        unsigned char order[19];
        for (unsigned i = 0; i < 19; ++i) order[i] = (m>>i)&1u;
        unsigned choice[16], seen = 0;
        const unsigned homes = FrontStripe::group(order,choice);
        for (unsigned i = 0; i < 16; ++i) {
            assert(choice[i] < 19);
            const unsigned v = 1u<<choice[i];
            assert(!(seen&v));
            seen |= v;
            assert(order[choice[i]] == ((homes >> (i/4))&1u));
        }
    }

    // The fallback may use any 16-bit phase. Each column and panel
    // owns two adjacent sectors that the phase can only exchange.
    for (unsigned bits = 0; bits < (1u<<16); ++bits)
        for (unsigned p = 0; p < 32; ++p)
            for (unsigned c = 0; c < 16; ++c) {
                unsigned x = FrontStripe::sector(p,c,0,bits);
                assert(FrontStripe::coordinate(p,c,0,bits) == (x<<9));
                assert(FrontStripe::coordinate(p,c,1,bits) == ((x^1u)<<9));
                assert((x>>1) == 4*p+c%4);
                assert((x^1u) == FrontStripe::sector(p,c,1,bits));
            }

    constexpr unsigned size = (32u<<20)/16u;
    std::vector<unsigned> image(size);
    for (unsigned group = 0; group < 16; ++group) {
        const unsigned bits = FrontStripe::columns(group);
        for (unsigned i = 0; i < size; ++i) {
            const unsigned f = i>>20, p = (i>>15)&31u, c = (i>>11)&15u;
            const unsigned sector = FrontStripe::sector(p,c,f,bits);
            const unsigned row = (sector << 1u) | ((i >> 10u) & 1u);
            const unsigned z = FrontStripe::z(c) + ((i>>7u)&7u);
            const unsigned at = (z<<16u) | (row<<7u) | (i&127u);
            assert(at < size && !image[at]);
            image[at] = i+1u;
        }
        // The same CTA posts two copies, to consecutive halves of the
        // shared panel. Check both potential completion orders.
        for (unsigned f = 0; f < 2; ++f)
            for (unsigned p = 0; p < 32; ++p)
                for (unsigned c = 0; c < 16; ++c) {
                    const unsigned z = FrontStripe::z(c);
                    const unsigned tag = ((f*32+p)*16+c)*2048;
                    unsigned shared[2048]{}, bytes = 0;
                    for (unsigned order = 0; order < 2; ++order) {
                        const unsigned half = order ^ (group & 1u);
                        const unsigned x = FrontStripe::coordinate(p,c,f,bits) + half*256u;
                        assert(x+256 <= 131072 && z+8 <= 32);
                        for (unsigned v = 0; v < 8; ++v) {
                            const unsigned start = (z+v)*1048576u + x*8u;
                            assert((start>>23) == c/4);
                            const unsigned near = (__builtin_parity(start&0xab000u)^
                                                   (group>>(start>>23)))&1u;
                            assert(near == f);
                            // Same footprint as the eight planes of the 3D panel.
                            assert((start >> 12) == (c/4*8+v)*256u +
                                                    FrontStripe::sector(p,c,f,bits));
                            for (unsigned j = 0; j < 128; ++j) {
                                unsigned& observed = image[start/16+j];
                                assert(observed);
                                shared[half*1024+v*128+j] = observed;
                                observed = 0;
                            }
                            bytes += 2048;
                        }
                    }
                    assert(bytes == 32768);
                    for (unsigned j = 0; j < 2048; ++j)
                        assert(shared[j] == tag+j+1u);
                }
    }
#ifdef TPOW_STRIPE_VMM
    for (unsigned i = 0; i <= 76; ++i) lifecycle(i);
    std::puts("VMM ownership and rollback at 76 construction operations OK");
#endif
    std::puts("524288 page patterns, 65536 phases and 33554432 W1/W2 vectors OK");
}

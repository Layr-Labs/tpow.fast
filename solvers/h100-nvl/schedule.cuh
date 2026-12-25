#pragma once

// 0: original 2x1 side (linear schedule); 1: ten 1x2 pairs;
// 2: one 2x4 mid cluster and six 1x2 pairs.
#ifndef TPOW_SIDE_TOPO
#define TPOW_SIDE_TOPO 2
#endif
#ifndef TPOW_STATIONARY_W
#define TPOW_STATIONARY_W 1
#endif
#ifndef TPOW_KREUSE
#define TPOW_KREUSE 1
#endif
#ifndef TPOW_BLOCK384
#define TPOW_BLOCK384 1
#endif
#ifndef TPOW_BLOCK_TILES
#define TPOW_BLOCK_TILES 2  // 2: BLOCK384 (1,263.785 live Yukon PB @ 354.78 W); 4: BLOCK768 (+0.86 W Yukon EDP -> 1,262.912, reverted)
#endif
#ifndef TPOW_READY_SLEEP
#define TPOW_READY_SLEEP 1
#endif
#ifndef TPOW_STAGGER_T
#define TPOW_STAGGER_T 15
#endif
#ifndef TPOW_USE_SAT
#define TPOW_USE_SAT 0
#endif
#ifndef __CUDACC__  // Earlier host replay tests only.
#ifndef TPOW_KOFFSET
#define TPOW_KOFFSET 0x002a8000u
#endif
#endif
#ifndef TPOW_HOIST_MAPA
#define TPOW_HOIST_MAPA 1
#endif
#ifndef TPOW_EMBED_CLEAN
#define TPOW_EMBED_CLEAN 1
#endif
#ifndef TPOW_X_HINT
#define TPOW_X_HINT 0
#endif
#ifndef TPOW_K_UNROLL
#define TPOW_K_UNROLL 4
#endif
#ifndef TPOW_TILES_PER_BLOCK
#define TPOW_TILES_PER_BLOCK 128
#endif
#ifndef TPOW_LAYER_BATCH_K
#define TPOW_LAYER_BATCH_K 39
#endif
#ifndef TPOW_CONTIG_L13
#define TPOW_CONTIG_L13 0
#endif
#ifndef TPOW_FAST_WARMUP
#define TPOW_FAST_WARMUP 1
#endif
#ifndef TPOW_PHASE_0404
#define TPOW_PHASE_0404 0
#endif

#include <stddef.h>

#ifdef __CUDACC__
#define SCHED_HD __host__ __device__ __forceinline__
#else
#define SCHED_HD inline
#endif

namespace tpow_schedule {

// Only for the opening SM lookup. The launch-index table also serves
// the closing and must keep the original two supplemental pairs.
// Rank the five pairs nearest the middle cluster by their lower SM ID.
// The two highest pairs handle the two X1 partitions. The far pair
// takes one of the four rows for the last two columns of layer two.
inline void opening_side_roles(const unsigned* sm, const int* near_pair,
                               int far_pair, unsigned char* role) {
    auto key = [&](int p) {
        return sm[2*p] < sm[2*p+1] ? sm[2*p] : sm[2*p+1];
    };
    int order[5];
    for (int i=0; i<5; ++i) {
        int j=i, p=near_pair[i];
        while (j>0 && key(order[j-1]) > key(p)) {
            order[j]=order[j-1];
            --j;
        }
        order[j]=p;
    }
    role[order[0]]=0;
    role[far_pair]=1;
    role[order[1]]=2;
    role[order[2]]=3;
    role[order[3]]=4;
    role[order[4]]=5;
}

static_assert(0 <= TPOW_SIDE_TOPO && TPOW_SIDE_TOPO <= 2);
static_assert(0 <= TPOW_STAGGER_T && TPOW_STAGGER_T < 16);
static_assert(TPOW_TILES_PER_BLOCK == 128 || TPOW_TILES_PER_BLOCK == 256 || TPOW_TILES_PER_BLOCK == 512);
static_assert(1 <= TPOW_LAYER_BATCH_K && TPOW_LAYER_BATCH_K <= 112);
static_assert(0 <= TPOW_CONTIG_L13 && TPOW_CONTIG_L13 <= 1);
static_assert(TPOW_BLOCK384 == 1 || (TPOW_LAYER_BATCH_K == 1 && TPOW_CONTIG_L13 == 0));
static_assert(TPOW_BLOCK_TILES == 2 || TPOW_BLOCK_TILES == 4 || TPOW_BLOCK_TILES == 8);
// Match four 2 MiB pages for each group of four output columns.
// Both 1 MiB halves of a page have the same home at a given sector.
// The eight sectors of a panel keep one offset in these eight halves.
struct FrontStripe {
    static constexpr unsigned pages = 16, candidates = pages + 3;
    static constexpr unsigned plane = 1u << 20u;
    static constexpr unsigned page = 2u * plane;

    // Each of the two bins can have a remainder of at most three.
    // 19 pages therefore give at least four complete sets of four.
    static unsigned group(const unsigned char* order, unsigned* chosen) {
        unsigned bin[2][4], size[2]{}, count = 0, homes = 0;
        for (unsigned i = 0; i < candidates && count < pages; ++i) {
            const unsigned h = order[i] & 1u;
            bin[h][size[h]++] = i;
            if (size[h] == 4) {
                for (unsigned j = 0; j < 4; ++j) chosen[count + j] = bin[h][j];
                homes |= h << (count >> 2);
                size[h] = 0;
                count += 4;
            }
        }
        return homes;
    }
    // A bit for each column. Bit 1 of the sector is column bit 0.
    static constexpr unsigned columns(unsigned homes) {
        unsigned bits = 0;
        for (unsigned c = 0; c < 16; ++c)
            bits |= (((homes >> (c >> 2u)) ^ c) & 1u) << c;
        return bits;
    }
    SCHED_HD static constexpr unsigned z(unsigned col) { return (col & 12u) << 1u; }
    SCHED_HD static constexpr unsigned sector(unsigned panel, unsigned col, unsigned half, unsigned bits) {
        // Bits 3, 5 and 7 of the sector are panel bits 0, 2 and 4.
        constexpr unsigned table = 0xa5a55a5au;
        const unsigned bit = ((bits >> col) ^ (table >> panel) ^ half) & 1u;
        return (panel << 3u) | ((col & 3u) << 1u) | bit;
    }
    // Put the orientation in the final coordinate position before
    // choosing the panel bit. Only a rotate and a masked OR remain
    // after the CTA supplies its base offset.
    SCHED_HD static unsigned coordinate(unsigned panel, unsigned col, unsigned half, unsigned bits) {
        constexpr unsigned table = 0xa5a55a5au;
        constexpr unsigned rotated = (table << 9u) | (table >> 23u);
        const unsigned fixed = ((col & 3u) << 10u);
        const unsigned key = rotated ^ (0u - (((bits >> col) ^ half) & 1u));
#ifdef __CUDA_ARCH__
        unsigned word;
        asm("shf.r.wrap.b32 %0, %1, %1, %2;" : "=r"(word) : "r"(key), "r"(panel));
#else
        const unsigned word = (key >> panel) | (key << ((32u-panel)&31u));
#endif
        return (fixed + (panel << 12u)) | (word & (1u << 9u));
    }
};

// The two panels sent by a pair of rows use complementary 2 KiB
// halves within a 4 KiB sector. Only the plane index depends on K/2.
// Choose a single orientation for the entire map during initialization.
struct PanelPlanes {
    static constexpr unsigned pages = 128u, candidates = 2*pages - 1;
    static constexpr unsigned plane = 1u << 20u;
    static constexpr unsigned page = 2u * plane;

    static unsigned group(const unsigned char* order, unsigned* chosen) {
        unsigned ones = 0;
        for (unsigned i = 0; i < candidates; ++i) ones += order[i] & 1u;
        const unsigned home = unsigned(ones >= pages);
        unsigned count = 0;
        for (unsigned i = 0; i < candidates && count < pages; ++i)
            if ((order[i] & 1u) == home) chosen[count++] = i;
        return home;
    }
    static constexpr unsigned columns(unsigned home) {
        // With one column every 64 KiB, bits 5 and 7 of the 4 KiB
        // sector index come from column bits 1 and 3.
        unsigned bits = 0;
        for (unsigned c = 0; c < 16; ++c)
            bits |= ((home ^ (c >> 1u) ^ (c >> 3u)) & 1u) << c;
        return bits;
    }
    SCHED_HD static constexpr unsigned z(unsigned panel) { return (panel >> 1u) << 4u; }
    SCHED_HD static constexpr unsigned line(unsigned panel, unsigned col, unsigned half, unsigned bits) {
        const unsigned bit = ((bits >> col) ^ half) & 1u;
        return (col << 5u) | (bit << 1u) | (panel & 1u);
    }
};

// Match eight 2 MiB pages for each group of eight output columns.
// Both 1 MiB halves of a page have the same home at a given sector.
// The sixteen 2 KiB rows of a panel occupy matching offsets.
// A 32 MiB matrix pair. Every slice of a panel starts at the same
// offset on all sixteen pages, so the second TMA coordinate is zero.
struct ClosingSlab {
    static constexpr unsigned pages = 16, candidates = 2*pages - 1;
    static constexpr unsigned page = 2u << 20u;
    static unsigned group(const unsigned char* order, unsigned* chosen) {
        unsigned ones = 0;
        for (unsigned i = 0; i < candidates; ++i) ones += order[i] & 1u;
        const unsigned home = unsigned(ones >= pages);
        unsigned count = 0;
        for (unsigned i = 0; i < candidates && count < pages; ++i)
            if ((order[i] & 1u) == home) chosen[count++] = i;
        return home;
    }
    static constexpr unsigned columns(unsigned home) {
        unsigned bits = 0;
        for (unsigned c = 0; c < 16; ++c)
            bits |= ((home ^ c ^ (c >> 2u)) & 1u) << c;
        return bits;
    }
    SCHED_HD static constexpr unsigned line(unsigned first, unsigned member, unsigned col,
                                            unsigned half, unsigned bits) {
        // first = twice the pair index. Its two copies at sector
        // bits 1..4 and 5..8 have identical parity under mask 0xab.
        const unsigned role = ((bits >> col) ^ half) & 1u;
        return (34u * first) ^ ((col << 2u) | (role << 1u) | (member & 1u));
    }
    SCHED_HD static constexpr unsigned vector(unsigned i, unsigned bits) {
        const unsigned panel = (i >> 15u) & 31u;
        const unsigned x = line(panel & ~1u, panel, (i >> 11u) & 15u, i >> 20u, bits);
        return (((i >> 7u) & 15u) << 17u) | (x << 7u) | (i & 127u);
    }
};

// Local 4 KiB sectors of a paired 192x256 tile. The four variable
// address bits for the two transfers, the group and the panel are
// outside 0xab. Set the fifth free bit to select the measured home.
struct PairedInputPage {
    static constexpr unsigned start(unsigned index, unsigned home) {
        const unsigned j=index&15u;
        const unsigned parity=(j ^ (j>>1u) ^ (j>>2u) ^ (j>>3u) ^ home)&1u;
        return (index>>4u)*512u + (j&3u) + ((j&4u)<<1u) + ((j&8u)<<2u) + parity*128u;
    }
    SCHED_HD static constexpr unsigned row(unsigned group) {
        return group==2u ? 256u : 16u*group;
    }
};

// Each triplet moves three sectors with element stride three. Two
// triplets make a 192x128 panel. The paired panel is 256 sectors on.
struct InputTriplet {
    static constexpr unsigned start(unsigned index, unsigned polarity) {
        constexpr unsigned table[2][12]={
            {4,13,20,34,44,53,130,140,149,164,173,180},
            {2,12,21,36,45,52,132,141,148,162,172,181}
        };
        return (index/12u)*512u + table[polarity&1u][index%12u];
    }
    SCHED_HD static constexpr unsigned row(unsigned group) {
        return group==2u ? 67u : 6u*group;
    }
    SCHED_HD static constexpr unsigned split(unsigned group) {
        return group==1u ? 58u : 3u;
    }
};

// A 64 KiB window contains two disjoint six-sector patterns. Every
// sector of the first pattern has low home parity zero, the other one.
struct InterleavedTriplets {
    static constexpr unsigned start(unsigned j, unsigned phase) {
        const unsigned parity = (phase ^ (j>>1u) ^ (j>>3u)) & 1u;
        return (j>>4u)*512u + (j&15u)*16u + (parity ? 2u : 7u);
    }
    SCHED_HD static constexpr unsigned origin(unsigned q, unsigned col) {
        return q ^ ((col>>1u)*256u + (col&1u)*3u);
    }
    SCHED_HD static constexpr unsigned row(unsigned q, unsigned group) {
        return group==2u ? (q^3u)+5u : q+6u*group;
    }
    SCHED_HD static constexpr int delta(unsigned q, unsigned group) {
        return group==1u ? int(q^3u)-int(q)-6 : (group==2u ? 5 : 3);
    }
};

// Two 12 KiB halves use strides 15 and 17 sectors. The spare
// sectors on each page hold the last 64 rows of Y1.
struct CrossTriples {
    static constexpr unsigned start(unsigned j, unsigned phase) {
        constexpr unsigned table[16]={10,14,19,23,74,78,83,87,130,134,155,159,194,198,219,223};
        return (j>>4u)*512u + (table[j&15u]^((phase&1u)<<3u));
    }
    static constexpr unsigned gap(unsigned page, unsigned order, unsigned phase) {
        constexpr unsigned table[8]={0,3,56,59,136,139,176,179};
        return page*512u + (order>>3u)*256u + (table[order&7u]^((phase&1u)<<3u));
    }
    SCHED_HD static constexpr unsigned origin(unsigned q, unsigned col) {
        return q ^ ((col>>1u)*256u + (col&1u)*26u);
    }
    SCHED_HD static constexpr unsigned row(unsigned q, unsigned group) {
        return group==2u ? (q^26u)+17u : q+30u*group;
    }
    SCHED_HD static constexpr int delta(unsigned q, unsigned group) {
        return group==1u ? int(q^26u)-int(q)-30 : (group==2u ? 17 : 15);
    }
};

// The first two activation arrays use 21 aligned pages. Each input
// bank needs three pages with equal local home bits in progression.
struct InputProgressions {
    unsigned pitch=0, bank[2]{}, middle[5]{};
    static constexpr unsigned pages=21;
    static constexpr unsigned full=(1u<<pages)-1;
    static constexpr unsigned index(unsigned v) {
        unsigned i=0;
        while(v>1) { v>>=1; ++i; }
        return i;
    }
    static constexpr InputProgressions find(unsigned bits) {
        InputProgressions m{};
        for(unsigned d=1;d<=4;++d) {
            unsigned avail=(full>>(2*d)) & ~((bits^(bits>>d))|(bits^(bits>>(2*d))));
            while(avail) {
                unsigned a=avail&-avail;
                avail^=a;
                const unsigned others=avail&~((a<<d)|(a<<(2*d)));
                if(!others)continue;
                const unsigned b=others&-others;
                m.pitch=d; m.bank[0]=index(a); m.bank[1]=index(b);
                unsigned left=full^((a|b)|((a|b)<<d)|((a|b)<<(2*d)));
                for(auto& page:m.middle) {
                    const unsigned bit=left&-left;
                    page=index(bit);
                    left^=bit;
                }
                return m;
            }
        }
        return m;
    }
    static constexpr unsigned sector(unsigned j, unsigned flip) {
        const unsigned p=(j^(j>>1u)^(j>>2u)^(j>>4u)^flip)&1u;
        return (j&3u)+((j&60u)<<1u)+(p<<7u);
    }
    constexpr unsigned start(unsigned j,unsigned bits) const {
        const unsigned i=bank[j>>6u];
        return i*512u+sector(j&63u,bits>>i);
    }
    constexpr unsigned first(unsigned g) const {
        return g==0 ? 0u : g==1 ? pitch*1024u : pitch*512u+4u;
    }
    constexpr int next(unsigned g) const {
        return g==1 ? 4-int(pitch*1024u) : int(pitch*512u);
    }
};

// Require a < b < a+d, so a single row coordinate can select
// either bank without changing the last tensor coordinate.
struct InterleavedPages {
    unsigned pitch=0, bank[2]{}, middle[5]{};
    static constexpr unsigned pages=30;
    static constexpr unsigned full=(1u<<pages)-1;
    static constexpr unsigned index(unsigned v) {
        unsigned i=0;
        while(v>1) { v>>=1; ++i; }
        return i;
    }
    static constexpr InterleavedPages find(unsigned bits) {
        InterleavedPages m{};
        for(unsigned d=2;d<=11;++d) {
            unsigned avail=(full>>(2*d)) & ~((bits^(bits>>d))|(bits^(bits>>(2*d))));
            while(avail) {
                unsigned a=avail&-avail;
                avail^=a;
                const unsigned others=avail&((a<<d)-a);
                if(!others)continue;
                const unsigned b=others&-others;
                m.pitch=d; m.bank[0]=index(a); m.bank[1]=index(b);
                unsigned left=full^((a|b)|((a|b)<<d)|((a|b)<<(2*d)));
                for(auto& page:m.middle) {
                    const unsigned bit=left&-left;
                    page=index(bit);
                    left^=bit;
                }
                return m;
            }
        }
        return m;
    }
    constexpr unsigned start(unsigned j,unsigned bits) const {
        const unsigned i=bank[j>>6u];
        return i*512u+InputProgressions::sector(j&63u,bits>>i);
    }
};

struct FoldedPlanes {
    static constexpr unsigned pages = 16, candidates = pages + 7;
    static constexpr unsigned plane = 1u << 20u;
    static constexpr unsigned page = 2u * plane;

    // Each of the two bins can have a remainder of at most seven.
    // 23 pages therefore give at least two complete sets of eight.
    static unsigned group(const unsigned char* order, unsigned* chosen) {
        unsigned bin[2][8], size[2]{}, count = 0, homes = 0;
        for (unsigned i = 0; i < candidates && count < pages; ++i) {
            const unsigned h = order[i] & 1u;
            bin[h][size[h]++] = i;
            if (size[h] == 8) {
                for (unsigned j = 0; j < 8; ++j) chosen[count + j] = bin[h][j];
                homes |= h << (count >> 3);
                size[h] = 0;
                count += 8;
            }
        }
        return homes;
    }
    static constexpr unsigned columns(unsigned homes) {
        // With the three column bits at positions 1..3, only bits
        // zero and two of the column contribute to the sector parity.
        unsigned bits = 0;
        for (unsigned c = 0; c < 16; ++c)
            bits |= (((homes >> (c >> 3u)) ^ c ^ (c >> 2u)) & 1u) << c;
        return bits;
    }
    SCHED_HD static constexpr unsigned z(unsigned col) { return (col & 8u) << 1u; }
    SCHED_HD static constexpr unsigned line(unsigned first, unsigned member, unsigned col,
                                            unsigned half, unsigned bits) {
        // first = 2*t. The sector uses t in its high four bits and
        // t XOR (2*col) in its low four bits except for the layer.
        // Thus t contributes twice to each of parity-bit pairs
        // (1,5) and (3,7). Clear bit 0 and restore the chosen layer.
        const unsigned bit = ((bits >> col) ^ half) & 1u;
        const unsigned fixed = ((col & 7u) << 2u) | (bit << 1u) | (member & 1u);
        return ((first * 17u) & 0x1fcu) ^ fixed;
    }
};

// Match the two matrices used by a given half across both phases.
// A set of sixteen equally oriented pages hands eight pages to each
// map at the same offsets, so both maps can share phase and addresses.
struct SharedPairPlanes : FoldedPlanes {
    static constexpr unsigned pages = 32, candidates = 47;

    static unsigned group(const unsigned char* order, unsigned* chosen) {
        unsigned bin[2][16], size[2]{}, groups = 0, homes = 0;
        for (unsigned i = 0; i < candidates && groups < 2; ++i) {
            const unsigned h = order[i]&1u;
            bin[h][size[h]++] = i;
            if (size[h] == 16) {
                for (unsigned j = 0; j < 8; ++j) {
                    const unsigned k = 8*groups + j;
                    chosen[k] = bin[h][j];
                    chosen[k+16] = bin[h][j+8];
                }
                homes |= h << groups;
                size[h] = 0;
                ++groups;
            }
        }
        return homes;
    }
};

// A 2 MiB page has 512 sectors. For each k in [0,16), 34*k
// repeats the same four bits at bit positions 1 and 5. Their
// contributions to parity under 0xab thus cancel. Use sector
// zero or one in each group, and both 2 KiB halves of the sector.
struct LocalPair {
    static constexpr unsigned pages = 272u;
    static constexpr unsigned page_size = 1u << 21u;
    static constexpr unsigned rows = 4096u;
    static constexpr unsigned width = 68u * 256u;
    // Front sectors 30*j, 30*j+1 for j=1..16 are disjoint
    // from the back sectors 34*k, 34*k+1 for k=0..15.
    static constexpr unsigned front_width = 60u * 256u;
    static constexpr unsigned front_rows = pages * 1024u / 60u;
    static constexpr unsigned opening(unsigned i, unsigned home) {
        const unsigned p = page(i);
        const unsigned x0 = (p%15u)*1024u + (home & 1u)*512u;
        const unsigned y0 = p*17u + p/15u + 1u;
        return x0 | (y0 << 16u);
    }
    SCHED_HD static constexpr unsigned front_vector(unsigned member, unsigned layer,
                                                     unsigned packed, unsigned v) {
        const unsigned block = x(packed, member, layer) >> 8u;
        return ((60u * ((packed >> 16u) + (v >> 7u)) + block) << 7u) | (v & 127u);
    }
    SCHED_HD static constexpr unsigned index(unsigned even, unsigned col) {
        return even * 8u + col;
    }
    static constexpr unsigned page(unsigned i) {
        return (i >> 4u) * 17u + (i & 15u);
    }
    static constexpr unsigned first(unsigned i, unsigned home) {
        return ((i & 15u) << 10u) | ((home & 1u) << 9u) | (y((i >> 4u) * 2u, i & 15u) << 16u);
    }
    SCHED_HD static constexpr unsigned x(unsigned base, unsigned member, unsigned layer) {
        return ((base & 0xffffu) ^ (layer << 9u)) | (member << 8u);
    }
    SCHED_HD static constexpr unsigned y(unsigned even, unsigned col) {
        return (even << 7u) + 15u * col;
    }
    SCHED_HD static constexpr unsigned vector(unsigned panel, unsigned col, unsigned layer,
                                                unsigned base, unsigned v) {
        const unsigned block = x(base, panel & 1u, layer) >> 8u;
        return ((68u * (y(panel & ~1u, col) + (v >> 7u)) + block) << 7u) | (v & 127u);
    }
};

// Encode the 16 measured home choices directly at the destination
// bit for each of the 32 panels. Both panels share the page bit.
struct OpeningPhase {
    // Each bit chooses a part of the 64 KiB weight pair. One
    // panel occupies 56 KiB in shared memory including its X.
    SCHED_HD static constexpr unsigned side_block(unsigned q) {
        return ((q & 2u) << 3u) | ((q & 1u) << 2u);
    }
    SCHED_HD static constexpr unsigned side_offset(unsigned q) {
        return (q >> 1u)*57344u + (q & 1u)*16384u;
    }
    // Each half-panel starts on a multiple of two 64 KiB blocks.
    SCHED_HD static constexpr unsigned tail(unsigned panel, unsigned col) {
        return (panel << 4u) | (col & 8u) | ((col & 4u) >> 1u);
    }
    static constexpr unsigned pack(unsigned order) {
        unsigned key = 0;
        for (unsigned p = 0; p < 16; ++p)
            key |= ((order >> p) & 1u) * 3u << (p*2u);
        return (key << 5u) | (key >> 27u);
    }
    static constexpr unsigned quad_key(unsigned order) {
        const unsigned k = pack(order);
        return (k >> 4) | (k << 28);
    }
    SCHED_HD static unsigned quad_line(unsigned panel, unsigned col, unsigned half, unsigned key) {
        const unsigned orient = key ^ (0u - (((0x6996u >> col) ^ half) & 1u));
#ifdef __CUDA_ARCH__
        unsigned word;
        asm("shf.r.wrap.b32 %0, %1, %1, %2;" : "=r"(word) : "r"(orient), "r"(panel));
#else
        const unsigned word = (orient >> panel) | (orient << ((32u-panel)&31u));
#endif
        return ((col & 1u) << 2u) | ((col & 2u) << 3u) | (word & 2u);
    }
    SCHED_HD static unsigned y(unsigned panel, unsigned col, unsigned half, unsigned key) {
        const unsigned orient = key ^ (0u - (((0x6996u >> col) ^ half) & 1u));
#ifdef __CUDA_ARCH__
        unsigned word;
        asm("shf.r.wrap.b32 %0, %1, %1, %2;" : "=r"(word) : "r"(orient), "r"(panel));
#else
        const unsigned word = (orient >> panel) | (orient << ((32u-panel)&31u));
#endif
        return ((col & 1u) << 6u) | (word & 32u);
    }
};

// The six planes of a strip must share one home decision per page.
// A plane can trade places with a plane in another group. Excluding
// the two candidates gives a strict 5-way majority on both sides.
struct HomeExchange {
    static int gain(unsigned a, unsigned b, unsigned first, unsigned second) {
        const unsigned change = (a ^ b) & (first ^ second);
        // Where both pairs differ, two mismatches either appear or
        // disappear. Else the total stays fixed. Return half the gain.
        return __builtin_popcount(change & (a ^ first))
             - __builtin_popcount(change & (a ^ second));
    }

    template<unsigned Pages, size_t N>
    static unsigned improve(const unsigned char* order, unsigned (&place)[N]) {
        static_assert(N % 6u == 0 && Pages && Pages <= 32);
        unsigned pattern[N], vote[N];
        bool active[N/6];
        for (size_t h = 0; h < N; ++h) {
            unsigned word = 0;
            for (unsigned q = 0; q < Pages; ++q)
                word |= unsigned(order[h*Pages+q]) << q;
            pattern[h] = word;
        }
        auto refresh = [&](size_t i) {
            unsigned diff = 0;
            for (unsigned k = 0; k < 6; ++k)
                diff |= pattern[place[i+k]] ^ pattern[place[i]];
            active[i/6] = diff != 0;
            if (!diff) return;
            for (unsigned k = 0; k < 6; ++k) {
                unsigned ones = 0, twos = 0, fours = 0;
                for (unsigned l = 0; l < 6; ++l) if (k != l) {
                    const unsigned x = pattern[place[i+l]], carry = ones & x;
                    fours |= twos & carry;
                    twos ^= carry;
                    ones ^= x;
                }
                vote[i+k] = fours | (twos & ones);
            }
        };
        for (size_t i = 0; i < N; i += 6) refresh(i);

        unsigned saved = 0;
        for (unsigned pass = 0; pass < 3; ++pass) {
            const unsigned start = saved;
            for (size_t i = 0; i < N; i += 6) {
                for (size_t j = i+6; j < N && active[i/6]; j += 6) {
                    if (!active[j/6]) continue;
                    size_t x = 0, y = 0;
                    int best = 0;
                    for (size_t u = i; u < i+6; ++u)
                        for (size_t v = j; v < j+6; ++v) {
                            const int d = gain(pattern[place[u]], pattern[place[v]], vote[u], vote[v]);
                            if (d > best) { best = d; x = u; y = v; }
                        }
                    if (!best) continue;
                    const unsigned tmp = place[x];
                    place[x] = place[y];
                    place[y] = tmp;
                    saved += 2u * unsigned(best);
                    refresh(i);
                    refresh(j);
                }
            }
            if (start == saved) break;
        }
        return saved;
    }
};

#ifndef __CUDACC__  // Earlier host replay tests only.
#ifndef TPOW_ENTRY_MAP
#define TPOW_ENTRY_MAP 3
#endif
// The opening can land on the two halves in either order. Following
// 0xChqrles fede0587, assign roles at entry. Only the half matters.
// Add every cluster's one-bit contribution at the same time as its
// leading block's arrival. No extra counter or wait is needed.
struct OpeningMap {
    // 0..7 block count, 8..14 main mask, 15..20 side mask,
    // 21..23 unknown main count, 24..26 unknown side count,
    // 31 cancellation. Each cluster contributes at most once.
    SCHED_HD static unsigned status(unsigned v) {
        return TPOW_ENTRY_MAP ? (v & 0x800000ffu) : v;
    }
    template<bool Side>
    SCHED_HD static unsigned mark(unsigned i,unsigned home) {
        if (!home) return 1u<<(Side?24u:21u);
        return (home==(Side?2u:1u)) ? 1u<<((Side?15u:8u)+i) : 0u;
    }
    SCHED_HD static unsigned count(unsigned x) {
#if defined(__CUDA_ARCH__)
        return __popc(x);
#else
        return unsigned(__builtin_popcount(x));
#endif
    }
    template<bool Side>
    SCHED_HD static unsigned role(unsigned word,unsigned i,unsigned initial) {
        constexpr unsigned split=Side?5u:4u;
        const unsigned unknown=(word>>(Side?24u:21u))&7u;
        const unsigned first=(word>>(Side?15u:8u))&(Side?63u:127u);
        if (unknown || count(first)!=split) return initial;
        const unsigned before=count(first&((1u<<i)-1u));
        return first&(1u<<i)?before:split+i-before;
    }
};

// A 32 KiB weight panel is eight 4 KiB sectors. Two groups of
// sixteen starts with constant home parity, one per storage policy.
#ifndef TPOW_FAN_STRIDE
#define TPOW_FAN_STRIDE 10
#endif
struct WeightFan {
    static constexpr unsigned pages = 64;
    static constexpr unsigned blocks = 1024;
    static constexpr unsigned period = TPOW_FAN_STRIDE;
    static_assert(period == 40 || period == 10);
    static constexpr unsigned group = period/5u;
    static constexpr size_t bytes = size_t(pages) << 21;
    static constexpr unsigned page(unsigned panel, unsigned col) {
        return 2u*panel + (col >> 3u);
    }
    static constexpr unsigned origin(unsigned panel, unsigned col, unsigned half, unsigned order) {
        constexpr unsigned close[8] = {2,34,120,162,248,290,376,418};
        const unsigned base = period == 10 ? close[col & 7u]
            : 8u + ((col & 3u) << 1u) + ((col & 4u) << 5u);
        const unsigned bit = __builtin_parity(base & 0xabu) ^ half ^ order;
        return page(panel,col)*512u + base + bit;
    }
    SCHED_HD static constexpr unsigned y(unsigned first) { return (first % group)*2u; }
    SCHED_HD static constexpr unsigned z(unsigned first) { return first / group; }
    SCHED_HD static constexpr unsigned vector(unsigned first, unsigned i) {
        return ((first + period*(i >> 8u)) << 8u) + (i & 255u);
    }
};

// Keep the raw and consumer weight banks and then the activation
// ring consecutive. 64 and 88 have the same residue modulo 12.
struct WeightPool {
    static constexpr size_t page = size_t(2u) << 20u;
    static constexpr size_t matrix = 4096u*4096u;
    static constexpr size_t packed = 4u*matrix;
    static constexpr size_t ring = 2u*packed;
    static constexpr size_t align_pad(size_t p) {
        return (page - (p & (page - 1u))) & (page - 1u);
    }
};
static_assert(WeightPool::ring == 64u * WeightPool::page);
static_assert(WeightPool::ring / WeightPool::page % 12u == 88u % 12u);

#endif
constexpr unsigned kMainBlocks = 112;
constexpr unsigned kMidBlocks = TPOW_SIDE_TOPO == 2 ? 8 : 0;
constexpr unsigned kSideBlocks = 20 - kMidBlocks;
constexpr unsigned kTilesPerBlock = TPOW_TILES_PER_BLOCK;
constexpr unsigned kLayerK = TPOW_LAYER_BATCH_K;
#ifndef __CUDACC__  // Earlier host replay tests only.

// A regular visit covers four rows of 192. A supplemental packet
// covers the same rows in 32 steps. Reserve an extra half visit for
// those 32 steps. See LotorSec 5f4d3f62 for measured end times.
constexpr unsigned balanced_packets(unsigned visits) {
    // Largest P satisfying 32.5 P <= visits-P.
    return (visits*2u)/67u;
}

SCHED_HD constexpr unsigned supplemental_col(unsigned visit, unsigned lane) {
    const unsigned flip = (visit & 8u) ? 7u : 0u;
    return 2u * ((visit & 7u) ^ flip) + lane;
}

// One word holds 32 strips. The high field is the line of the
// first page. Its lower 18 bits are zero. Pack the 16 measured
// parity bits into the available low field, two strips per bit.
template<unsigned Pages>
SCHED_HD constexpr unsigned strip_block(unsigned first, unsigned bits) {
    static_assert(Pages >= 16u && (Pages & (Pages - 1u)) == 0u);
    unsigned pair = first >> 1;
    unsigned page = (pair / Pages) * (6u * Pages) + pair % Pages;
    return (page << 14) | ((bits >> (pair & 16u)) & 65535u);
}
SCHED_HD constexpr unsigned strip_from_block(unsigned v, unsigned word) {
    return (word & 0xffff0000u) | ((v & 31u) << 13) |
           (((word >> ((v >> 1u) & 15u)) & 1u) << 5);
}

#endif
constexpr unsigned kRows = (kMainBlocks + kMidBlocks + kSideBlocks) * kTilesPerBlock / 16 * 192;
constexpr unsigned kActRows = TPOW_BLOCK384 ? (192u * TPOW_BLOCK_TILES) : kRows;
constexpr unsigned kActStride = kActRows * 128;
constexpr size_t kGridActBytes = size_t(kRows) * 4096ull;
static_assert(kRows == kTilesPerBlock * 1584u && kRows % kActRows == 0 && kRows % 128 == 0);
static_assert(static_cast<unsigned long long>(kRows) * 4096ull < (1ull << 32));
static_assert(size_t(kLayerK + 1u) * kGridActBytes <= 90ull * 1024ull * 1024ull * 1024ull);

// SW128 stays entirely within a row. All 192-row transfers start on a
// multiple of 192, so even a two-panel copy needs no boundary fixup.
SCHED_HD constexpr unsigned act_offset(unsigned panel, unsigned row) {
    return (((row / kActRows) * 32 + panel) * kActRows + row % kActRows) * 128;
}

// 64-bit byte offset for multi-grid contiguous BLOCK384 buffers (> 4 GiB when K * kRows * 4096 >= 2^32).
// Inner u32 index is in units of 128 B (max < 2^29 even at K=32, T=256), avoiding 64-bit div/mod.
SCHED_HD constexpr size_t act_offset_64(unsigned panel, unsigned row) {
    if constexpr (TPOW_BLOCK384) {
        return size_t(((row / kActRows) * 32u + panel) * kActRows + (row % kActRows)) * 128ull;
    } else {
        return (size_t(panel) * kRows + size_t(row)) * 128ull;
    }
}

// Fast division-free offset when row == tile_row * 192 (since kActRows == {2,4,8} * 192).
SCHED_HD constexpr unsigned act_offset_tile(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        constexpr unsigned kShift = (TPOW_BLOCK_TILES == 8) ? 3u : ((TPOW_BLOCK_TILES == 4) ? 2u : 1u);
        constexpr unsigned kMask  = TPOW_BLOCK_TILES - 1u;
        return ((((tile_row >> kShift) * 32u + panel) * kActRows) + ((tile_row & kMask) * 192u)) * 128u;
    } else {
        return (panel * kRows + tile_row * 192) * 128;
    }
}

SCHED_HD constexpr size_t act_offset_tile_64(unsigned panel, unsigned tile_row) {
    if constexpr (TPOW_BLOCK384) {
        constexpr unsigned kShift = (TPOW_BLOCK_TILES == 8) ? 3u : ((TPOW_BLOCK_TILES == 4) ? 2u : 1u);
        constexpr unsigned kMask  = TPOW_BLOCK_TILES - 1u;
        return size_t((((tile_row >> kShift) * 32u + panel) * kActRows) + ((tile_row & kMask) * 192u)) * 128ull;
    } else {
        return (size_t(panel) * kRows + size_t(tile_row) * 192ull) * 128ull;
    }
}

template<bool Wide>
SCHED_HD constexpr auto act_offset_tile_sel(unsigned panel, unsigned tile_row) {
    if constexpr (Wide) {
        return act_offset_tile_64(panel, tile_row);
    } else {
        return act_offset_tile(panel, tile_row);
    }
}

// A four-word load covers two adjacent lanes of one output pair (53523dd4).
SCHED_HD constexpr unsigned head_pair_col(unsigned f) {
    return (f >> 5) * 8u + (f & 1u) * 4u;
}
SCHED_HD constexpr unsigned head_pair_word(unsigned f) {
    return ((f >> 1) & 15u) * 8u + head_pair_col(f) / 4u;
}

// The H4 visit starts from the high K bands on even visits and the low
// bands on odd visits. Their first 6 K256 reads retire the overlap.
#ifndef TPOW_Y3_OVERLAP
#define TPOW_Y3_OVERLAP 12u
#endif
constexpr unsigned kY3Overlap = TPOW_Y3_OVERLAP, kY3Prefix = TPOW_Y3_OVERLAP;
static_assert(kY3Overlap >= 2u && kY3Overlap <= 12u && (kY3Overlap & 1u) == 0u);
#ifndef __CUDACC__  // Earlier host replay tests only.
// A row counter can describe a first group, the complete row and its
// credit return. The prefix writers' unit must exceed *all* remaining
// writer credits, even on the final visit with three separate releases.
#ifndef TPOW_Y3_HEAD
#define TPOW_Y3_HEAD 0
#endif
constexpr unsigned kY3Head = TPOW_Y3_HEAD;
static_assert(kY3Head == 0 || kY3Head == 2 || kY3Head == 4);
static_assert(kY3Head <= kY3Prefix);
constexpr unsigned kY3Weight = kY3Head == 2 ? 73u : kY3Head == 4 ? 37u : 1u;
constexpr unsigned kY3Credit = kY3Head ? 2u : 1u;
constexpr unsigned kY3Rest = 3u * (16u - kY3Head);
constexpr unsigned kY3Full = kY3Rest + 3u * kY3Head * kY3Weight;
constexpr unsigned kY3First = kY3Head ? kY3Full - kY3Rest : kY3Full;
constexpr unsigned kY3Epoch = kY3Full + 16 * kY3Credit;
static_assert(!kY3Head || (kY3Weight > kY3Rest && kY3Epoch == 512));
SCHED_HD constexpr unsigned y3_increment(unsigned col, unsigned visit) {
    // At L4 both operands reverse their pairs after the odd-visit XOR.
    const unsigned step = col ^ ((visit & 1u) ? 1u : 15u);
    return step < kY3Head ? kY3Weight : 1u;
}

#endif
#ifndef TPOW_DUAL_CLOSE
#define TPOW_DUAL_CLOSE 0
#endif
// Store the twenty overlapping Y3 bands of each row in the unused
// sectors of the six planes that contain the first two Y2 strips.
struct ClosingBands {
    static constexpr unsigned count = 80;
    // Eight pairs per page. Step forty keeps all six sectors at
    // the same parity. The second member starts four sectors later.
    static constexpr unsigned gap = 40u * 4096u;
    static constexpr unsigned compact(unsigned i, unsigned phase) {
        constexpr unsigned at[8] = {0, 3, 9, 10, 136, 139, 265, 266};
        return (((1u + i / 8u) << 9u) + (at[i & 7u] ^ (phase & 1u))) << 5u;
    }
    SCHED_HD static constexpr unsigned index(unsigned r, unsigned visit, unsigned band) {
        return r * 20u + (visit & 1u) * 4u + band;
    }
    // Sector bit two is reserved for the second member of a pair.
    // Bit zero is the complement of the Y2 choice in this pair of sectors.
    static constexpr unsigned line(unsigned i, unsigned first) {
        const unsigned off = ((i & 1u) << 1u) | ((i >> 1u) << 3u);
        unsigned parity = (off & 0xabu);
        parity ^= parity >> 4;
        parity ^= parity >> 2;
        parity ^= parity >> 1;
        return (off | ((parity ^ first ^ 1u) & 1u)) << 5u;
    }
    SCHED_HD static constexpr unsigned slice(unsigned line0, unsigned part, unsigned stride) {
        return line0 + (part >> 1u) * 128u + (part & 1u) * 3u * stride;
    }
};

// A single stream can reuse the prefix early. Two streams each own
// their full 3 MiB and wait until the last read before returning space.
struct ClosingRing {
    static constexpr unsigned slots = TPOW_DUAL_CLOSE ? 2u : 1u;
    static constexpr unsigned lag = 4u + slots;
    SCHED_HD static constexpr unsigned word(unsigned visit) {
        return visit & (slots - 1u);
    }
    SCHED_HD static constexpr unsigned epoch(unsigned visit) {
        return visit / slots;
    }
    static constexpr unsigned pitch = TPOW_DUAL_CLOSE ? 32u : (32u - 2u * kY3Overlap);
};
SCHED_HD constexpr unsigned y3_regular_base(unsigned row, unsigned visit) {
    static_assert(TPOW_BLOCK384 && TPOW_BLOCK_TILES == 2 && TPOW_KREUSE);
    constexpr unsigned pitch = ClosingRing::pitch;
    return ((row >> 1u) * (32u + pitch) + (visit & 1u) * pitch) * kActStride;
}

// H2 starts at low K on even visits. Shift those pages forward so
// adjacent visits share only their first kY1Prefix reads.
#ifndef __CUDACC__  // Earlier host replay tests only.
#ifndef TPOW_Y1_OVERLAP
#define TPOW_Y1_OVERLAP 10u
#endif
constexpr unsigned kY1Prefix = TPOW_Y1_OVERLAP;
#ifndef TPOW_Y1_RETURN_WARP
#define TPOW_Y1_RETURN_WARP -1
#endif
static_assert(kY1Prefix >= 4u && kY1Prefix <= 12u && (kY1Prefix & 1u) == 0u);

// With four sweeps the two CTAs in an input pair finish a physical
// half after sweeps 1 and 3. Publish one count of two for that half.
#ifndef TPOW_X1_HALF
#define TPOW_X1_HALF 1
#endif
SCHED_HD constexpr unsigned x1_half_word(unsigned seq, unsigned pair) {
    return (seq & ~1u) + pair;
}

// Let the embedding run ahead while the readers finish a previous visit.
// Only the online, page-local path uses this bank index.
#ifndef TPOW_X1_BANKS
#define TPOW_X1_BANKS 1
#endif
constexpr unsigned kX1Banks = TPOW_X1_BANKS;
static_assert(kX1Banks == 1 || kX1Banks == 2);
#ifndef TPOW_X1_FULL
#define TPOW_X1_FULL 1
#endif
constexpr bool kX1Full = TPOW_X1_FULL && TPOW_X1_HALF && kX1Banks == 2;
SCHED_HD constexpr unsigned x1_full_word(unsigned seq, unsigned pair) {
    return 2u * (seq / 4u) + pair;
}
constexpr unsigned kX1OddPanel = (kX1Banks - 1u) * 128u;
SCHED_HD constexpr unsigned x1_bank(unsigned visit) {
    return (visit & (kX1Banks - 1u)) * 64u;
}

// Each set of 64 X1 entries uses eight independent 2 MiB pages.
// Change only the host table. Preserve each pair, the page and its
// measured placement bit. Spread simultaneous rows over separate slots.
#ifndef TPOW_X1_STAGGER
#define TPOW_X1_STAGGER 0
#endif
// Fall back to two slots on each of the last four X1 pages. Within
// each half page X1 uses sectors 4..27 of every 32-sector slice.
// Each of the 24 pairs of head units needs one 4 KiB sector.
// Use three pairs of candidate sectors per slice. The low bit
// of the chosen sector closes parity under the usual 0xab mask.
struct HeadSlots {
    static constexpr unsigned size = 8u, lag = ClosingRing::lag;
    SCHED_HD static constexpr unsigned page(unsigned slot) {
        return 4u + (slot >> 1u);
    }
    SCHED_HD static constexpr unsigned start(unsigned slot, unsigned side) {
        return (page(slot)<<21u) | ((slot&1u)<<20u) | ((side&1u)<<12u);
    }
    SCHED_HD static constexpr unsigned relative(unsigned unit) {
        const unsigned block = unit/2u;
        const unsigned pair = block%3u==2u ? 30u : 2u*(block%3u);
        const unsigned sector = (block/3u)*32u + pair;
        const unsigned parity = ((sector>>1u)^(sector>>3u)^(sector>>5u)^(sector>>7u))&1u;
        return ((sector|parity)<<12u) | ((unit&1u)<<11u);
    }
    // If the alignment reserve is a whole page, place all
    // eight strips there. Each uses 24 out of 32 sector pairs.
    static constexpr unsigned extra=8u;
    static constexpr bool fits(size_t alignment_gap,size_t bytes) {
        return alignment_gap<=bytes &&
               size_t(extra+1u)*(size_t(1u)<<21u)<=bytes-alignment_gap;
    }
    static constexpr unsigned reserve_base(unsigned slot,unsigned side) {
        return (extra<<21u)|(slot<<18u)|(((side^(slot>>1u))&1u)<<12u);
    }
    static constexpr unsigned reserve_delta(unsigned unit) {
        // Even sectors 0,2,...,46 within a 64-sector region.
        const unsigned parity=((unit>>1u)^(unit>>3u)^(unit>>5u))&1u;
        return ((unit&~1u)|parity)<<12u | ((unit&1u)<<11u);
    }
    SCHED_HD static constexpr unsigned prefix(unsigned visits) {
        return visits>lag ? 48u*(visits-lag) : 0u;
    }
    SCHED_HD static constexpr bool tail(unsigned u, unsigned packed) {
        return packed && (u-packed)<48u*lag;
    }
};

constexpr unsigned x1_slot(unsigned i) {
    return TPOW_X1_STAGGER ? i ^ (((i >> 4u) & 3u) << 1u) : i;
}
constexpr unsigned x1_start(unsigned j, unsigned near_a) {
    const unsigned origin = (j >> 3u) * 512u + (j & 7u) * 32u + 4u;
    return origin + (((near_a ^ j ^ (j >> 2u)) & 1u) << 3u);
}

// The online square first layer alternates visits and traverses
// four input sweeps. One word holds the 16-bit input sector and
// the two varying bytes Y and V. Z and W are fixed for the CTA.
struct OpeningStep {
    unsigned sector, y, v;
};
SCHED_HD constexpr unsigned opening_pair(unsigned index) {
    return (index & 15u) ^ ((index >> 4u) * 2u);
}
SCHED_HD constexpr OpeningStep opening_step(unsigned index, unsigned row, unsigned col,
                                           unsigned first, unsigned phase) {
    const unsigned pair = (index & 15u) ^ ((index >> 4u) * 14u);
    const unsigned panel = 2u * pair + (row & 1u);
    const unsigned bit = ((phase >> pair) ^ (0x6996u >> col)) & 1u;
    return {first + ((col & 2u) << 7u) + (col & 1u)*9u,
            ((col & 1u) << 6u) | (bit << 5u),
            (panel << 2u) | ((col & 8u) >> 2u)};
}

// Each 32 KiB W1 tile is sixteen 2 KiB rows. Use the high
// halfword of a joint request for its complete row coordinate.
SCHED_HD constexpr unsigned opening_weight_row(unsigned index, unsigned row, unsigned col) {
    const unsigned pair = (index & 15u) ^ (index & 16u ? 14u : 0u);
    const unsigned panel = 2u * pair + (row & 1u);
    return 16u * (16u * panel + col);
}

// A 192 x 256 group occupies q + 3*[0,5] and the same sectors
// 256 positions further into a page. Eight fit in 32-sector slices.
// One more crosses the slice boundary in the middle of the half-page.
constexpr unsigned kY1Pitch = 32u - kY1Prefix;
constexpr unsigned kY1Entries = 4u * kY1Pitch;
constexpr unsigned kXPageCount = 8u * kX1Banks;
constexpr unsigned kNearPages = kXPageCount + (kY1Entries - kXPageCount + 8u) / 9u;
SCHED_HD constexpr unsigned y1_key(unsigned row, unsigned visit, unsigned pair) {
    return row * kY1Pitch + ((visit & 1u) ^ 1u) * (16u - kY1Prefix) + pair;
}
// Number by column so each page has consecutive row groups. Use
// the ninth position on every X1 page before filling new pages.
constexpr unsigned y1_place(unsigned key) {
    return 4u * (key % kY1Pitch) + key / kY1Pitch;
}
constexpr unsigned y1_frame(unsigned place) {
    return place < kXPageCount ? place : kXPageCount + (place - kXPageCount) / 9u;
}
constexpr unsigned y1_origin(unsigned place, unsigned side) {
    const unsigned page = y1_frame(place);
    const unsigned slot = place < kXPageCount ? 8u : (place - kXPageCount) % 9u;
    return slot == 8u ? 512u * page + (side ? 116u : 124u)
                      : x1_start(8u * page + slot, side);
}

// Byte 3 of each operand ends in the same position in the final word
// as its operand number. The unused bytes can stay in their register.
#ifndef TPOW_PACK_ALT
#define TPOW_PACK_ALT 0
#endif
constexpr unsigned kPackAB = TPOW_PACK_ALT ? 0x3270 : 0x7373;
constexpr unsigned kPackCD = TPOW_PACK_ALT == 1 ? 0x3217 :
                             TPOW_PACK_ALT == 2 ? 0x3270 :
                             TPOW_PACK_ALT == 3 ? 0x3710 : 0x7373;
constexpr unsigned kPackMerge = TPOW_PACK_ALT == 1 ? 0x4713 :
                                TPOW_PACK_ALT == 2 ? 0x5713 :
                                TPOW_PACK_ALT == 3 ? 0x6713 : 0x5410;
static_assert(TPOW_PACK_ALT >= 0 && TPOW_PACK_ALT <= 3);
SCHED_HD constexpr unsigned pack_input(unsigned i) {
    const unsigned intermediate = (kPackMerge >> (4*i)) & 7;
    const unsigned pair = intermediate < 4 ? kPackAB : kPackCD;
    return (intermediate < 4 ? 0 : 8) + ((pair >> (4*(intermediate & 3))) & 7);
}
static_assert(pack_input(0) == 3 && pack_input(1) == 7 &&
              pack_input(2) == 11 && pack_input(3) == 15);

// Within each sixteen-word group put the two pairs used by a lane
// next to one another. Keep the low bit for the usual register swap.
SCHED_HD constexpr unsigned paired_bias_index(unsigned i) {
    return (i & ~14u) | ((i & 6u) << 1) | ((i & 8u) >> 2);
}
SCHED_HD constexpr unsigned paired_bias_offset(unsigned j, unsigned lane) {
    return (j >> 1) * 16 + lane * 4 + (j & 1u) * 2;
}

// Start the wide reads after the ten pairs available at step 14.
// A boundary at 16 leaves the lead-in to the first group untouched.
#ifndef TPOW_OPEN_PAIRS_BASE
#define TPOW_OPEN_PAIRS_BASE 32
#endif
constexpr unsigned kOpenPairsBase = TPOW_OPEN_PAIRS_BASE;
static_assert(kOpenPairsBase >= 10u && kOpenPairsBase <= 32u && kOpenPairsBase % 2u == 0u);
SCHED_HD constexpr unsigned open_bias_index(unsigned k) {
    return (k & 255u) < 8u * kOpenPairsBase ? k : paired_bias_index(k);
}

// L3 preloads a different number of pairs for each shape.
// Keep the original order at least through the longest prefix.
#ifndef TPOW_L3_PAIRS_BASE
#define TPOW_L3_PAIRS_BASE 32
#endif
constexpr unsigned kL3PairsBase = TPOW_L3_PAIRS_BASE;
static_assert(kL3PairsBase >= 10u && kL3PairsBase <= 32u && kL3PairsBase % 2u == 0u);
SCHED_HD constexpr unsigned l3_bias_index(unsigned k) {
    return (k & 255u) < 8u * kL3PairsBase ? k : paired_bias_index(k);
}

// L4 keeps the early pairs single. Once the first accumulators
// have been consumed, a warp can load two pairs at once.
#ifndef TPOW_HEAD_PAIRS_BASE
#define TPOW_HEAD_PAIRS_BASE 8
#endif
constexpr unsigned kHeadPairsBase = TPOW_HEAD_PAIRS_BASE;
static_assert(kHeadPairsBase >= 8u && kHeadPairsBase <= 32u && kHeadPairsBase % 2u == 0u);
SCHED_HD constexpr unsigned head_bias_index(unsigned k) {
    return (k & 255u) < 8u * kHeadPairsBase ? k : paired_bias_index(k);
}

// On regular L1 sweeps the second bias tile is idle. Fill it once
// with the alternating bases. Up to 64 lanes fit at both parities.
#ifndef TPOW_DST_LANES
#define TPOW_DST_LANES 0
#endif
constexpr unsigned kDstLanes = TPOW_DST_LANES;
static_assert(kDstLanes == 0u || kDstLanes == 5u || kDstLanes == 6u);
SCHED_HD constexpr unsigned dst_slot(unsigned tid, unsigned iter) {
    constexpr unsigned size = 1u << kDstLanes;
    return (tid & (size-1u)) + size * (iter & 1u);
}
SCHED_HD constexpr unsigned dst_hi(unsigned tid) {
    return (tid >> 7) * 8192u + ((tid & 127u) & ~((1u << kDstLanes)-1u)) * 32u;
}

// In the fused opening, a regular CTA writes one 256-channel band.
// The first four loads come from a single cluster, including on odd visits.
#ifndef TPOW_Y1_HEAD
#define TPOW_Y1_HEAD 4
#endif
constexpr unsigned kY1Head = TPOW_Y1_HEAD;
static_assert(kY1Head == 0u || kY1Head == 4u || kY1Head == 8u);
static_assert(kY1Head <= kY1Prefix);
// A non-issuer must observe a transfer posted after acquiring the
// remaining bands. Otherwise keep the ordered wait on the issuer.
constexpr int kY1ReturnWarp = kY1Head < kY1Prefix ? TPOW_Y1_RETURN_WARP : -1;
static_assert(kY1ReturnWarp == -1 || kY1ReturnWarp == 0 || kY1ReturnWarp == 1 || kY1ReturnWarp == 8);
SCHED_HD constexpr unsigned y1_writer_slot(unsigned row, unsigned col, unsigned visit) {
    if constexpr (!kY1Head) return row;
    const unsigned order = col ^ ((visit & 1u) ? 14u : 0u);
    return row + 4u * unsigned(order >= kY1Head);
}
constexpr unsigned kY1First = kY1Head ? 3u * kY1Head : 48u;
constexpr unsigned kY1Rest = 48u - kY1First;

// Each non-final early writer contributes three. A future input half
// has just two writers and cannot replace a missing output. No future
// input exists on the last visit, where writers can contribute singly.
#ifndef TPOW_EARLY_EPOCH
#define TPOW_EARLY_EPOCH 0
#endif
struct EarlyEpoch {
    static constexpr unsigned stride = 32u;
    static constexpr unsigned period = 2u + kY1First + 16u;
    SCHED_HD static constexpr bool joint(unsigned visit, unsigned sweep) {
        return visit != 0u && sweep == 1u;
    }
    SCHED_HD static constexpr unsigned at(unsigned pair, unsigned part) {
        return stride * (2u * pair + part);
    }
    SCHED_HD static constexpr unsigned start(unsigned v, unsigned n) {
        return period * v + 2u * (v + 1u < n);
    }
    SCHED_HD static constexpr unsigned read(unsigned v, unsigned n) {
        return start(v, n) + kY1First;
    }
};

// A failed space check can retry less often if many readers are
// still using the slot. The group opening the next layer gets
// a shorter interval. Only an acquire of the counter can grant it.
#ifndef TPOW_CREDIT_PACE
#define TPOW_CREDIT_PACE 0  // 0 off, 1 prioritize early Y1, 2 equal periods
#endif
static_assert(0 <= TPOW_CREDIT_PACE && TPOW_CREDIT_PACE <= 2);
SCHED_HD constexpr unsigned retry_ns(unsigned missing, bool early) {
    const unsigned capped = missing > 16u ? 16u : missing;
    return TPOW_CREDIT_PACE ? capped * (TPOW_CREDIT_PACE == 1 && early ? 16u : 32u) : 0u;
}
SCHED_HD constexpr bool y1_priority(unsigned meta, unsigned visit) {
    return kY1Head && y1_writer_slot((meta >> 2) & 3u, (meta >> 4) & 15u, visit) < 4u;
}

// The first half of X1 visit v+1 and the returns for Y1 visit
// v-1 are both needed at the last stage of L1 visit v. Pack the
// three counts in one single-use word, independently for each pair.
//   bits 0..1   two embedding publishers or none
//   bits 2..6   sixteen readers of the low row
//   bits 7..11  sixteen readers of the high row
// No field can carry into another field, so testing its high bit
// is equivalent to observing the complete count.
#ifndef TPOW_Y1_X1_GATE
#define TPOW_Y1_X1_GATE 0
#endif
static_assert(TPOW_Y1_X1_GATE >= 0 && TPOW_Y1_X1_GATE <= 2);

// The two writers advance independent counters at half boundaries.
// Each word has a single publisher for the duration of a launch.
#ifndef TPOW_X1_PROGRESS
#define TPOW_X1_PROGRESS 0
#endif
static_assert(0 <= TPOW_X1_PROGRESS && TPOW_X1_PROGRESS <= 2);

// Adjacent visits consume the common bands in opposite pair order.
// The later producer group needs only the earlier common pairs.
// Return those after a transfer posted behind BOTH row acquires.
#ifndef TPOW_Y1_FAST_RETURN
#define TPOW_Y1_FAST_RETURN 0
#endif
constexpr unsigned kY1RestReads = kY1Prefix - kY1Head;
constexpr bool kY1SplitBack = TPOW_Y1_FAST_RETURN && kY1Head != 0u &&
                              kY1RestReads > kY1Head && !TPOW_Y1_X1_GATE;
// Group the first four bands in their own physical slots on both
// parities. The common prefix has the same layout in transfer order.
// Two tails use disjoint slots. This is separate from FAST_RETURN,
// which keeps the natural column order and returns later writers first.
#ifndef TPOW_Y1_ORDERED
#define TPOW_Y1_ORDERED 0
#endif
constexpr bool kY1Ordered = TPOW_Y1_ORDERED && kY1Head == 4u && kY1Prefix > kY1Head &&
                           !TPOW_Y1_FAST_RETURN && !TPOW_Y1_X1_GATE && TPOW_KREUSE;
SCHED_HD constexpr unsigned ordered_band(unsigned step, unsigned v) {
    return step + (((v & 1u) && step >= kY1Prefix) ? 16u - kY1Prefix : 0u);
}
SCHED_HD constexpr unsigned ordered_pair(unsigned col, unsigned v) {
    return ordered_band(col ^ ((v & 1u) ? 14u : 0u), v);
}
SCHED_HD constexpr unsigned y1_space_slot(unsigned meta, unsigned visit) {
    const unsigned row = (meta >> 2) & 3u;
    return kY1SplitBack || kY1Ordered ? y1_writer_slot(row, (meta >> 4) & 15u, visit) : row;
}
// A row credit is released only after the remaining writers were
// acquired. They can contribute at most 36, one less than one early
// group. Even on the final visit no subset can counterfeit either goal.
#ifndef TPOW_Y1_ONE_WORD
#define TPOW_Y1_ONE_WORD 0
#endif
constexpr bool kY1OneWord = TPOW_Y1_ONE_WORD && kY1Head == 4u &&
                            !kY1SplitBack && !kY1Ordered && !TPOW_Y1_X1_GATE;
constexpr unsigned kY1Lead = 37u;
constexpr unsigned kY1Credit = kY1OneWord ? 2u : 1u;
constexpr unsigned kY1EarlyGoal = kY1Lead * kY1First;
constexpr unsigned kY1AllGoal = kY1EarlyGoal + kY1Rest;
constexpr unsigned kY1Period = kY1AllGoal + 16u * kY1Credit;
static_assert(!kY1OneWord || (kY1Lead > kY1Rest && kY1Period == 512u));
SCHED_HD constexpr unsigned y1_increment(unsigned meta, unsigned v) {
    return kY1OneWord && y1_priority(meta, v) ? kY1Lead : 1u;
}
SCHED_HD constexpr unsigned y1_wait_goal(bool read, unsigned count, unsigned visit) {
    if constexpr (kY1OneWord)
        return kY1Period * visit + (!read ? kY1Period :
                                    count == kY1First ? kY1EarlyGoal : kY1AllGoal);
    return kY1Head ? count * (visit + 1u) : 64u * visit + (read ? 48u : 64u);
}
// Warp eight starts the third warpgroup. It can use the normal
// ready wait after each even step, without polling stage one twice.
#ifndef TPOW_X1_RETURN_WARP
#define TPOW_X1_RETURN_WARP 0
#endif
static_assert(TPOW_X1_RETURN_WARP == 0 || TPOW_X1_RETURN_WARP == 1 ||
              (TPOW_X1_RETURN_WARP >= 8 && TPOW_X1_RETURN_WARP <= 11));
SCHED_HD constexpr unsigned x1_return_word(unsigned visit, unsigned t, unsigned pair) {
    return 4u * visit + ((t & 8u) >> 2u) + pair;
}
constexpr bool kX1Progress = TPOW_X1_PROGRESS && TPOW_X1_HALF &&
                             kX1Banks == 1 && !TPOW_Y1_X1_GATE;
SCHED_HD constexpr unsigned x1_progress_word(unsigned pair, unsigned writer = 0u) {
    return pair * (TPOW_X1_PROGRESS == 2 ? 2u : 32u) + writer;
}
SCHED_HD constexpr unsigned x1_half_epoch(unsigned seq) {
    return (seq >> 1u) + 1u;
}
SCHED_HD constexpr bool x1_available(unsigned ordinal, unsigned a, unsigned b) {
    return (a < b ? a : b) > ordinal;
}

SCHED_HD constexpr unsigned front_gate_word(unsigned visit, unsigned row) {
    return 4u * (visit + 1u) + (row >> 1);
}
SCHED_HD constexpr unsigned front_gate_add(unsigned row) {
    return (row & 1u) ? 128u : 4u;
}
SCHED_HD constexpr unsigned front_gate_mask(unsigned visit, unsigned steps, unsigned row) {
    return (visit ? 16u * front_gate_add(row) : 0u) | (visit + 1u < steps ? 2u : 0u);
}


// Active weight senders receive a self credit. Other issuers must
// participate in the local join before they can reuse their stage.
#ifndef TPOW_FRONT_COLLECTOR
#define TPOW_FRONT_COLLECTOR 0
#endif
SCHED_HD constexpr unsigned front_collector(unsigned row, unsigned slot) {
    static_assert(TPOW_FRONT_COLLECTOR == 0 || TPOW_FRONT_COLLECTOR == 4 || TPOW_FRONT_COLLECTOR == 8);
    return ((row >> 1u) == slot) ? TPOW_FRONT_COLLECTOR * 32u : 0u;
}
// Dense seven-peer route from the shared opening and closing layout.
SCHED_HD constexpr unsigned front_row(unsigned id) {
    return (0xe44e4ee4u >> ((id & 15u) * 2u)) & 3u;
}
SCHED_HD constexpr unsigned front_col(unsigned id) {
    return (0x0f5aa5f0u >> ((id & 15u) * 2u)) & 3u;
}
SCHED_HD constexpr unsigned front_peer(unsigned rank, unsigned row, unsigned tid) {
    const unsigned codes = (row & 2u) ? 0x10ca6feu : 0xfeca610u;
    return (rank & 15u) ^ ((codes >> (4u * (tid & 7u))) & 15u);
}
// For the last 8 KiB transfer give each column a different issuer.
// For a pair of rows, alternate the low row bit (the two pairs
// take opposite choices). All ranks share the same column panel.
struct ProjectionShare {
    SCHED_HD static constexpr unsigned sender(unsigned rows,unsigned row,unsigned col) {
        return rows==4 ? col : (row&2u)|((col^(row>>1))&1u);
    }
    SCHED_HD static constexpr unsigned lane(unsigned row,unsigned target) {
        return ((target&2u) ? 5u : 0u) + ((row^target)&1u);
    }
    SCHED_HD static constexpr unsigned mask(unsigned rows,unsigned rank,unsigned column_mask) {
        return rows==4 ? column_mask : 3u << (rank&14u);
    }
    static constexpr bool valid(unsigned rows) {
        unsigned leaders[4]={};
        for (unsigned r=0;r<16;++r) {
            unsigned row=front_row(r),col=front_col(r),target=sender(rows,row,col);
            unsigned q=front_peer(r,row,lane(row,target));
            if (front_row(q)!=target || front_col(q)!=col) return false;
            if (q==r) ++leaders[row];
            unsigned column=0,group=0;
            for (unsigned j=0;j<16;++j) if (front_col(j)==col) {
                column|=1u<<j;
                if (sender(rows,front_row(j),col)==target) group|=1u<<j;
            }
            if (mask(rows,r,column)!=group || !(group&(1u<<q))) return false;
        }
        for (auto k:leaders) if (k!=4u/rows) return false;
        return true;
    }
};
static_assert(ProjectionShare::valid(2u) && ProjectionShare::valid(4u));

// The two even columns send rows 0..95 of the two L4 input
// panels. Lane 7 maps back to this rank. The other three row
// destinations use lanes 2..4. Each even column gets two
// votes per block, one from WG0 and one from WG1.
SCHED_HD constexpr unsigned l4_low_lanes(unsigned rank) {
    return (front_col(rank)&1u) ? 0x18u : 0x84u;
}
SCHED_HD constexpr unsigned l4_vote_count(unsigned rank) {
    return (front_col(rank)&1u) ? 4u : 8u;
}

// The last step of this visit and first step of its successor
// interleave with two projections. The first four multiplies must
// retire before the turn releases the lower panel. Keep three
// nonempty commits on step 15 for wait_group 2.
#ifndef TPOW_CUT_LAST
#define TPOW_CUT_LAST 6
#endif
static_assert(5 <= TPOW_CUT_LAST && TPOW_CUT_LAST <= 7);
SCHED_HD constexpr unsigned l4_projection_cut(unsigned phase) {
    return phase == 15u ? TPOW_CUT_LAST : phase == 17u ? 5u : 0u;
}

// The last 96 rows of one panel are free once WG1 and WG2 retire.
// Step zero starts in the upper panel, step one in the lower. Each
// selected column collects four votes at the same private CTA offset.
SCHED_HD constexpr unsigned l4_early_col(unsigned step) {
    return step ? 1u : 3u;
}
SCHED_HD constexpr unsigned l4_ready_offset(unsigned step) {
    return step ? 16u : 24u;
}
constexpr unsigned long long l4_return_lanes(unsigned step) {
    unsigned long long codes = 0;
    for (unsigned rank = 0; rank < 16; ++rank) {
        const unsigned row = front_row(rank);
        unsigned i = 0;
        for (; i < 7; ++i) {
            unsigned dst = front_peer(rank, row, i);
            if (front_row(dst) == row && front_col(dst) == l4_early_col(step)) break;
        }
        codes |= static_cast<unsigned long long>(i) << (4 * rank);
    }
    return codes;
}
static_assert(l4_return_lanes(1) == 0x3322004444552233ull);

SCHED_HD constexpr bool front_sends(unsigned lane, unsigned slot) {
    return lane - 2u * slot < 5u;
}

// On a fixed-weight turn only the activation senders need credits.
// M=4,N=4 uses three row peers. M=4,N=2 uses rank xor 4 only.
// For a row that normally issues W we must still reach seven or
// four votes. Put all the missing weight votes onto one row edge.
#ifndef TPOW_ROW_ONLY
#define TPOW_ROW_ONLY 0  // L12 square, L12 middle, L3 square, L3 middle
#endif
static_assert(0 <= TPOW_ROW_ONLY && TPOW_ROW_ONLY < 16);
template<bool Middle>
SCHED_HD constexpr bool row_sender(unsigned tid) {
    return Middle ? tid == 0u : (tid - 2u < 3u);
}
template<bool Middle>
SCHED_HD constexpr unsigned row_votes(unsigned tid, unsigned row, unsigned slot) {
    return (row >> 1u) == slot && (Middle || tid == 2u) ? (Middle ? 4u : 5u) : 1u;
}

#else
constexpr unsigned kY1Prefix = 10u;
#endif
SCHED_HD constexpr unsigned y1_page(unsigned rq, unsigned visit) {
    static_assert(TPOW_KREUSE && TPOW_BLOCK384 && TPOW_BLOCK_TILES == 2);
    constexpr unsigned delta = 32u - 2u * kY1Prefix;
    return ((rq >> 1u) * (32u + delta) + ((visit & 1u) ^ 1u) * delta) * kActStride;
}

struct Tile {
    unsigned row, col, phase, bank; // tile coordinates, K panel rotation, bias bank
    bool load_bias, reuse_w, reuse_x, x_evict_first;
};

template<int M, int N>
SCHED_HD constexpr Tile tile_at(unsigned block, unsigned it, unsigned steps=kTilesPerBlock) {
    if constexpr (TPOW_STATIONARY_W && TPOW_SIDE_TOPO != 0) {
        // Main assigns both halves of bands 0..2 and the low half of 3.
        // Splitting an octet into two portable clusters changes no coordinates.
        if constexpr (M == 2) {
            unsigned band = block / 32;
            unsigned half = (block / 16) & 1;
            // Band 0..2 half=1 is the final reader of its 384-row strip; half=0 and band 3 keep X warm in L2.
            bool evict_x = (band < 3 && half == 1);
            unsigned ph = TPOW_PHASE_0404 ? ((band & 1u) * 4u) : (band * 8u);
            return {8 * it + 2 * band + block % 2, block / 2 % 16, ph, 0,
                    it == 0, it != 0, false, evict_x};
        } else if constexpr (N == 8) {
            // Mid 1x8 is the second & final reader of band 3's even row.
            return {8 * it + 6, 8 + block, TPOW_PHASE_0404 ? 4u : 24u, 0, it == 0, it != 0, false, true};
        } else {
            // With no mid grid the first eight side CTAs take its even row.
            constexpr unsigned tail = kSideBlocks - 4;
            if (block < tail) {
                // Mid covers columns 8..11 on both rows. Two side pairs cover the rest.
                if constexpr (TPOW_SIDE_TOPO == 2)
                    return {8 * it + 6 + block / 4, 12 + block % 4, TPOW_PHASE_0404 ? 4u : 24u, 0,
                            it == 0, it != 0, false, block % 4 >= 2};
                bool evict_x = ((block % 8) >= 6);
                return {8 * it + 6 + (block + kMidBlocks) / 8, 8 + block % 8, TPOW_PHASE_0404 ? 4u : 24u, 0,
                        it == 0, it != 0, false, evict_x};
            }
            // The same four column groups cover steps/4 supplemental
            // row tiles for any positive multiple of eight steps.
            const unsigned n=steps/4;
            unsigned ph = it / n, u = it % n;
            return {8*steps + ((ph & 1) ? n-1-u : u), 4 * ph + block - tail, 0, ph & 1,
                    u == 0, u != 0, u == 0 && it != 0, ph == 3};
        }
    } else {
        // Linear comparison schedule. Each grid owns a disjoint row range.
        constexpr bool main = M == 2 && N != 1;
        constexpr bool mid = (M == 1 && N == 8);
        constexpr unsigned blocks = main ? kMainBlocks : mid ? kMidBlocks : kSideBlocks;
        constexpr unsigned first = main ? 0 : (kMainBlocks + (mid ? 0 : kMidBlocks)) * kTilesPerBlock / 16;
        unsigned tile = block + it * blocks, strip = tile / (16 * M), col = tile / M % 16;
        return {first + strip * M + tile % M, col, (strip * 8) & 31,
                main ? col / 8 : (N == 1 ? 0 : it & 1), !main || it < 2, false, false, true};
    }
}

constexpr unsigned kXBytes = 192 * 128;
constexpr unsigned kWBytes = 256 * 128;
#ifndef __CUDACC__  // Earlier host replay tests only.

// Twelve routed L3 columns each supply a 2 KiB slice of a 24 KiB row.
// The supplemental pair uses the remaining rows after the regular region.
SCHED_HD constexpr unsigned clear_vector(unsigned visit, unsigned meta, unsigned tid) {
    const unsigned row = 4u*visit + ((meta >> 2u) & 3u);
    const unsigned col = (meta >> 4u) & 15u;
    return (12u*row + col)*128u + tid%128u;
}
#endif
constexpr unsigned kPanelBytes = kXBytes + kWBytes;
constexpr unsigned kStageBytes = 2 * kPanelBytes;
#ifndef __CUDACC__  // Earlier host replay tests only.

// Two 64 KiB weights at the ends. Six 16 KiB sections between them.
// At the turn two adjacent sections hold each extra 32 KiB weight.
// This leaves two 16 KiB sections for staggered input transfers.
// Units in the address calculation below are 16 KiB.
struct TurnSix {
    SCHED_HD static constexpr unsigned rank(unsigned row,unsigned col) {
        const unsigned codes=(row&2u) ? 0x284eu : 0xc6a0u;
        return ((codes>>(4u*col))&15u)|(row&1u);
    }
    static constexpr unsigned slot=16384u;
    SCHED_HD static constexpr unsigned band(unsigned v, unsigned t) {
        return t^((v&1u)?15u:0u);
    }
    SCHED_HD static constexpr unsigned bank(unsigned v,unsigned t) {
        return (v^t)&1u;
    }
    // The band at step 15 and the next band's step 0 coincide.
    // The last physical panel spans both half fields.
    SCHED_HD static constexpr unsigned weight(unsigned v,unsigned t,unsigned panel) {
        return t==15u || t==0u ?
            (panel?6u:4u+4u*bank(v,t)) : (10u*bank(v,t)+2u*panel);
    }
    SCHED_HD static constexpr unsigned extra(unsigned v, unsigned t) {
        return (v+(t<2u))&1u;
    }
    SCHED_HD static constexpr unsigned section(unsigned v,unsigned t,unsigned wg) {
        if (t==15u || t<2u)
            return 4u+4u*extra(v,t)+((wg+unsigned(t==0u))&1u);
        if (wg==2u) return 6u+bank(v,t);
        return 4u+4u*bank(v,t)+wg;
    }
    // The rank that retires a section supplies the return
    // for the next occupant two groups later in tensor order.
    SCHED_HD static constexpr unsigned next_group(unsigned t,unsigned g) {
        return t==14 ? g : (g ? g-1u : 2u);
    }
    SCHED_HD static constexpr unsigned next_turn(unsigned t,unsigned g) {
        return t==15u && g!=0u;
    }
    SCHED_HD static constexpr unsigned next_step(unsigned t,unsigned g) {
        return t==14 ? 15u : ((t+unsigned(g!=0u))&15u);
    }
    SCHED_HD static constexpr unsigned next_gate(unsigned t,unsigned g) {
        return (t==14u ? 0u : t==15u ? 2u : 5u+3u*t)+g;
    }
    SCHED_HD static constexpr unsigned order(unsigned t,unsigned wg) {
        return (t==15u ? 0u : (t+1u)*3u)+wg;
    }
};

// The first 128 rows of Y1 fill three aligned pages before X1.
// The last 64 rows fit between the input packets on pages 0..3.
// The remaining input pages stay available for the head fallback.
// Use two sector numbers per 32-bit entry. Each sector has 4 KiB.
struct NestedY1 {
    static constexpr unsigned prefix=3, rows=4, bands=22;
    static constexpr unsigned start(unsigned k, unsigned home) {
        const unsigned n=k&31u;
        // Bits 2,4,8 are free for row quarters and the second panel.
        const unsigned b=(n&3u)|((n&4u)<<1u)|((n&24u)<<3u);
        const unsigned bit=(n^(n>>1)^(n>>2)^(n>>4)^home)&1u;
        return (k>>5u)*512u+b+(bit<<5u);
    }
    static constexpr unsigned tail(unsigned row, unsigned band, unsigned home) {
        // Greedily take the first available {s,s+4} pair in each
        // half page after reserving the eight X1 groups.
        constexpr unsigned picks[2][bands]={
            {25,26,33,34,60,63,89,90,97,98,129,130,156,159,185,186,193,194,220,223,249,250},
            {1,2,28,31,57,58,65,66,92,95,121,122,153,154,161,162,188,191,217,218,225,226}
        };
        return (prefix+row)*512u+picks[home&1u][band];
    }
    static constexpr unsigned pack(unsigned key, const unsigned char* pages) {
        const unsigned row=key/bands, band=key%bands, k=band*rows+row;
        return start(k,pages[k>>5u]) | (tail(row,band,pages[prefix+row])<<16u);
    }
    SCHED_HD static constexpr unsigned store_sector(unsigned code, unsigned wg) {
        return wg==2u ? code>>16u : (code&65535u)+16u*wg;
    }
    SCHED_HD static constexpr unsigned slice(unsigned code, unsigned col) {
        return ((col&1u) ? code>>16u : code&65535u)+256u*(col>>1);
    }
    SCHED_HD static constexpr unsigned dest(unsigned col) {
        return (col>>1)*kPanelBytes+(col&1u)*16384u;
    }
};
#endif
constexpr unsigned kBiasBytes = 256 * 4;
#ifndef __CUDACC__  // Earlier host replay tests only.
// The interval between two global transfers of a retained W2
// panel spans 32 steps. At 14/15 the other visit's panel differs
// by 2*14. The four side rows share one quartet per column.
SCHED_HD constexpr unsigned refresh_w2(unsigned panel, unsigned owner) {
    return (panel ^ 28u) + owner;
}
#endif
// The last step of each pair still completes the same 512-channel
// chunk. Its first and second K256 portions can be issued in either
// order, independently for each set of four output column groups.
SCHED_HD constexpr unsigned pair_phase(unsigned panel, unsigned col) {
    return panel ^ ((col >> 1u) & 2u);
}
// Select one of the four adjacent K256 steps. This permutes the
// order only within a group of four. It also commutes with the
// change of direction on the next visit.
SCHED_HD constexpr unsigned four_phase(unsigned panel, unsigned col) {
    return panel ^ ((col >> 1u) & 6u);
}
struct Transfer {
    unsigned panel, bytes;
    bool x, w, bias;
};

template<bool Head>
SCHED_HD constexpr Transfer transfer(Tile tile, unsigned it, unsigned t) {
    // XOR preserves slot parity and swaps 14,15 with 0,1 at each turn.
    unsigned kt = TPOW_KREUSE && (it & 1) ? t ^ 14 : t;
    bool reuse = TPOW_KREUSE && t < 2;
    bool x = !(reuse && tile.reuse_x && (!Head || t == 0));
    bool w = !(reuse && tile.reuse_w);
    bool bias = t == 2 && tile.load_bias;
    return {(2 * kt + tile.phase) & 31,
            (x ? 2 * kXBytes : 0) + (w ? 2 * kWBytes : 0) + (bias ? kBiasBytes : 0),
            x, w, bias};
}

#ifdef __CUDACC__
// Only consumer waits may sleep. Producer empty[] waits use the short form.
__device__ __forceinline__ void wait_stage(unsigned bar, unsigned parity) {
    asm volatile("{ .reg .pred p;\n"
#if TPOW_READY_SLEEP
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1, 10000000;\n"
#else
                 "again: mbarrier.try_wait.parity.shared::cta.b64 p, [%0], %1;\n"
#endif
                 "@!p bra again; }" :: "r"(bar), "r"(parity) : "memory");
}
#endif

} // namespace tpow_schedule
#undef SCHED_HD

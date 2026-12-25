#pragma once
#include <stdint.h>
#include "wire_layout.h"

// After the successor-weighted assignment, exchange runs between two
// 32-quad cycles. Only the choice of channel permutation is affected.
#ifdef __CUDACC__
#define CHAIN_HD __host__ __device__ __forceinline__
#else
#define CHAIN_HD inline
#endif

namespace chain_exchange {

struct Pair {
    unsigned a, b;
};

CHAIN_HD Pair slots(unsigned pair, unsigned parity, unsigned round,
                    unsigned step, unsigned shift) {
    // First eight cycles against the last eight, changing partners each round.
    const unsigned partner = 8u + ((pair + 3u * round) & 7u);
    return {64u * pair + 2u * step + parity,
            64u * partner + 2u * ((step + shift) & 31u) + parity};
}

struct Delta {
    int column, boundary;
};

// Same physical links as tpow_parc4::joint_cost. Both column neighbors
// belong to the opposite parity. W4 reads the panels in reverse order.
CHAIN_HD int column_gain(const uint8_t* cols, const uint16_t* p, bool reverse,
                         unsigned q, unsigned i, unsigned old_row, unsigned new_row) {
    const unsigned same = p[4u * (q ^ 1u) + i];
    int gain = int(cols[old_row + same]) - int(cols[new_row + same]);
    const bool internal = (((q >> 4) ^ q) & 1u) != 0u;
    if (internal || ((q >> 5) & 3u) != (((q & 1u) ^ unsigned(reverse)) ? 3u : 0u)) {
        const int stride = !internal && reverse ? -49 : 15;
        const int other = int(q) + ((q & 1u) ? stride : -stride);
        const unsigned k = p[4 * other + i];
        gain += int(cols[old_row + k]) - int(cols[new_row + k]);
    }
    return gain;
}

// This edge joins the two current groups to the next two. If the decisions
// agree, the original edges survive (possibly in the other cycle).
CHAIN_HD int crossing_gain(const uint8_t* rows, unsigned a, unsigned b,
                           unsigned next_a, unsigned next_b) {
    return int(rows[a + next_a]) + int(rows[b + next_b])
         - int(rows[a + next_b]) - int(rows[b + next_a]);
}

CHAIN_HD Delta delta(const uint8_t* rows, const uint8_t* cols, const uint16_t* p,
                     bool reverse, Pair q, unsigned i, int column_weight) {
    const unsigned a = 4096u * p[4 * q.a + i], b = 4096u * p[4 * q.b + i];
    const uint16_t* na = p + 4u * ((q.a & ~63u) | ((q.a + 2u) & 63u));
    const uint16_t* nb = p + 4u * ((q.b & ~63u) | ((q.b + 2u) & 63u));
    const unsigned rot = (i + 1u) & 3u;
    return {column_weight * (column_gain(cols, p, reverse, q.a, i, a, b) +
                             column_gain(cols, p, reverse, q.b, i, b, a)),
            11 * crossing_gain(rows, a, b, na[rot], nb[rot]) +
             3 * crossing_gain(rows, a, b, na[i], nb[i])};
}

struct Path {
    int gain;
    unsigned mask;
};

CHAIN_HD Path best(Path a, Path b) {
    return (a.gain > b.gain || (a.gain == b.gain && a.mask < b.mask)) ? a : b;
}

CHAIN_HD Path concat(Path a, Path b) {
    return {a.gain + b.gain, a.mask | b.mask};
}

// Row = swap at the start of the interval. Column = swap just past its end.
// Each step owns its outgoing boundary, including the edge 31 -> 0.
struct Table {
    Path v[2][2];
};

CHAIN_HD Table single(Delta d, unsigned step) {
    const unsigned bit = 1u << step;
    Table t;
    t.v[0][0] = {0, 0};
    t.v[0][1] = {d.boundary, 0};
    t.v[1][0] = {d.column + d.boundary, bit};
    t.v[1][1] = {d.column, bit};
    return t;
}

CHAIN_HD Table join(Table a, Table b) {
    Table c;
    for (int i = 0; i != 2; ++i)
        for (int j = 0; j != 2; ++j)
            c.v[i][j] = best(concat(a.v[i][0], b.v[0][j]), concat(a.v[i][1], b.v[1][j]));
    return c;
}

CHAIN_HD Path close_cycle(Table t) {
    return best(t.v[0][0], t.v[1][1]);
}

#if defined(__CUDACC__)
// One block per alignment. Four warps load the four positions of every
// quad. Warp zero composes transfer tables for lengths 2, 4, 8, 16, 32.
__global__ void __launch_bounds__(128)
score_runs(const uint8_t* __restrict__ dist, const uint16_t* __restrict__ perm,
           uint64_t* __restrict__ choices, unsigned parity, unsigned round) {
    constexpr unsigned full = 0xffffffffu;
    const unsigned step = threadIdx.x & 31u, i = threadIdx.x >> 5;
    const unsigned layer = blockIdx.y, pair = blockIdx.x >> 5, shift = blockIdx.x & 31u;
    const uint8_t* rows = dist + (layer << 24);
    const uint8_t* cols = rows + (4u << 24);
    const Pair q = slots(pair, parity, round, step, shift);
    __shared__ Delta part[4][32];
    part[i][step] = delta(rows, cols, perm + 4096u * layer, layer == 2u, q, i, TPOW_D4_K_WEIGHT);
    __syncthreads();
    if (i != 0u) return;

    Delta d{};
    #pragma unroll
    for (unsigned j = 0; j < 4; ++j) {
        d.column += part[j][step].column;
        d.boundary += part[j][step].boundary;
    }
    Table t = single(d, step);
    #pragma unroll
    for (unsigned width = 1; width < 32; width *= 2) {
        Table right;
        #pragma unroll
        for (int r = 0; r < 2; ++r) {
            #pragma unroll
            for (int c = 0; c < 2; ++c) {
                right.v[r][c].gain = __shfl_down_sync(full, t.v[r][c].gain, width);
                right.v[r][c].mask = __shfl_down_sync(full, t.v[r][c].mask, width);
            }
        }
        t = join(t, right);
    }
    if (step == 0) {
        const Path pick = close_cycle(t);
        choices[layer * 256u + blockIdx.x] = (uint64_t(pick.gain) << 32) | pick.mask;
    }
}

// One warp per pair. All candidates read the same old layout. After the
// kernel boundary only this warp owns these two cycles, and the winning
// shift maps lanes bijectively to the slots of the second cycle.
__global__ void __launch_bounds__(32)
apply_runs(const uint64_t* __restrict__ choices, uint16_t* __restrict__ perm,
           unsigned parity, unsigned round) {
    constexpr unsigned full = 0xffffffffu;
    constexpr unsigned max_gain = 32u * 4u * 255u * (4u * TPOW_D4_K_WEIGHT + 2u * (11u + 3u));
    static_assert(max_gain < (1u << 27));
    const unsigned lane = threadIdx.x;
    const uint64_t offer = choices[blockIdx.x * 32u + lane];
    const unsigned key = (unsigned(offer >> 32) << 5) | (31u - lane);
    const unsigned shift = 31u - (__reduce_max_sync(full, key) & 31u);
    const unsigned mask = __shfl_sync(full, unsigned(offer), shift);
    if ((mask >> lane) & 1u) {
        const Pair q = slots(blockIdx.x & 7u, parity, round, lane, shift);
        uint16_t* p = perm + 4096u * (blockIdx.x >> 3);
        #pragma unroll
        for (unsigned j = 0; j < 4; ++j) {
            const uint16_t a = p[4u * q.a + j];
            p[4u * q.a + j] = p[4u * q.b + j];
            p[4u * q.b + j] = a;
        }
    }
}
#endif

// Sources in the same color share no links. The change on an accepted
// cycle is the sum of its local changes. Link weights follow dadon
// fd873ea6, except for the serial weight from akki-rock05 5f5a3634.
namespace triples {
constexpr unsigned kw = 12;
constexpr unsigned bound = 255u * (124u + 32u + 4u * (28u + 2u*kw + 4u + 2u));
static_assert(6u * bound < (1u<<20));
CHAIN_HD unsigned slot(unsigned id, unsigned color) {
    return ((id & ~3u)<<2) | ((id&2u)<<2) | (((id>>1)^(color>>1))&1u)*4u |
           ((id&1u)<<1) | ((id^color)&1u);
}
struct Order { unsigned a, b, c, d; };
CHAIN_HD Order orientation(unsigned rank) {
    const unsigned a = rank/6u;
    unsigned b = (rank/2u)%3u;
    b += b >= a;
    const unsigned m = 15u ^ (1u << a) ^ (1u << b);
    const unsigned small = (m&1u) ? 0u : (m&2u) ? 1u : 2u;
    const unsigned sum = 6u-a-b;
    const unsigned c = rank&1u ? sum-small : small;
    return {a,b,c,sum-c};
}
CHAIN_HD unsigned serial_neighbor(unsigned q, bool reverse) {
    const bool internal = (((q>>4)^q)&1u) != 0u;
    if (!internal && ((q>>5)&3u) == (((q&1u)^unsigned(reverse)) ? 3u : 0u))
        return 1024u;
    const int stride = !internal && reverse ? -49 : 15;
    return unsigned(int(q) + ((q&1u) ? stride : -stride));
}

struct Cycle { int delta; unsigned id; };
CHAIN_HD unsigned cycle_code(unsigned a, unsigned b, unsigned c) {
    // All rotations of the same exchange have one tie key.
    // The pair {a,b} repeats the smaller of a and b at the end.
    if (c==a) return (a < b) ? (a<<16)|(b<<8)|a : (b<<16)|(a<<8)|b;
    if (a<b && a<c) return (a<<16)|(b<<8)|c;
    if (b<c) return (b<<16)|(c<<8)|a;
    return (c<<16)|(a<<8)|b;
}
CHAIN_HD unsigned successor(unsigned a, unsigned id) {
    const unsigned x=id>>16, y=(id>>8)&255u, z=id&255u;
    return a==x ? y : a==y ? z : x;
}
CHAIN_HD bool improves(Cycle n, Cycle o) {
    return n.delta<o.delta || (n.delta==o.delta && n.id<o.id);
}

#if defined(__CUDACC__) && TPOW_CYCLE_PASSES
// Warp lanes 0..15 price the row links, 16..31 price the column
// links. Entry 4*j+i is the cost of vertex j in output position i.
__global__ void __launch_bounds__(256)
score_options(const uint8_t* __restrict__ costs, const uint16_t* __restrict__ perm,
              unsigned* __restrict__ prices, unsigned color) {
    const unsigned lane=threadIdx.x&31u, layer=blockIdx.y;
    const unsigned x=8*blockIdx.x+threadIdx.x/32;
    const unsigned q=slot(x>>8,color), src=slot(x&255u,color);
    const uint16_t* p=perm+(layer<<12);
    const uint8_t* rows=costs+(layer<<24);
    const uint8_t* cols=rows+(4u<<24);
    const unsigned j=(lane>>2)&3u, i=lane&3u;
    const unsigned u=4096u*p[4*src+j];
    unsigned v;
    if (lane<16) {
        const unsigned l=4*((q&~63u)|((q+62u)&63u));
        const unsigned h=4*((q&~63u)|((q+2u)&63u));
        v=3u*(rows[u+p[l+i]]+rows[u+p[h+i]])
         +11u*(rows[u+p[l+((i+3)&3u)]]+rows[u+p[h+((i+1)&3u)]]);
    } else {
        const unsigned other=serial_neighbor(q,layer==2);
        v=kw*cols[u+p[4*(q^1u)+i]];
        if (other<1024u) v+=kw*cols[u+p[4*other+i]];
        v+=4u*cols[u+p[4*(q^8u)+i]]+2u*cols[u+p[4*(q^4u)+i]];
    }
    const unsigned inside=(lane<16 ? rows : cols)[u+p[4*src+i]];
    v+=__shfl_xor_sync(0xffffffffu,v,16);
    const Order s=orientation(lane<24 ? lane:0);
    const unsigned value=
          __shfl_sync(0xffffffffu,v,4*s.a)
        + __shfl_sync(0xffffffffu,v,4*s.b+1)
        + __shfl_sync(0xffffffffu,v,4*s.c+2)
        + __shfl_sync(0xffffffffu,v,4*s.d+3)
        + 35u*__shfl_sync(0xffffffffu,inside,4*s.a+s.b)
        + 31u*__shfl_sync(0xffffffffu,inside,4*s.b+s.c)
        + 34u*__shfl_sync(0xffffffffu,inside,4*s.c+s.d)
        + 24u*__shfl_sync(0xffffffffu,inside,4*s.d+s.a)
        + 16u*(__shfl_sync(0xffffffffu,inside,16+4*s.a+s.c)
              +__shfl_sync(0xffffffffu,inside,16+4*s.b+s.d));
    const unsigned best=__reduce_min_sync(0xffffffffu,lane<24 ? (value<<5)|lane : ~0u);
    if (!lane) prices[(layer<<16)+x]=best;
}

__global__ void __launch_bounds__(256)
pick_cycles(const unsigned* __restrict__ prices, unsigned* __restrict__ pick) {
    const unsigned a=blockIdx.x, c=threadIdx.x;
    const unsigned* w=prices+(blockIdx.y<<16);
    const int tail=int(w[256*c+a]>>5)-int(w[257*c]>>5)-int(w[257*a]>>5);
    Cycle best{0,~0u};
    #pragma unroll 4
    for (unsigned b=0;b<256;++b) {
        const int d=tail+int(w[256*a+b]>>5)+int(w[256*b+c]>>5)-int(w[257*b]>>5);
        if (d>=0 || d>best.delta || b==a || b==c) continue;
        const Cycle move{d,cycle_code(a,b,c)};
        if (improves(move,best)) best=move;
    }
    const unsigned mask=0xffffffffu;
    __shared__ Cycle winners[8];
    const int minimum=__reduce_min_sync(mask,best.delta);
    const unsigned id=__reduce_min_sync(mask,best.delta==minimum ? best.id : ~0u);
    if ((c&31u)==0) winners[c>>5]=Cycle{minimum,id};
    __syncthreads();
    if (c<8u) {
        const Cycle candidate=winners[c];
        const int low=__reduce_min_sync(0xffu,candidate.delta);
        const unsigned out=__reduce_min_sync(0xffu,candidate.delta==low ? candidate.id : ~0u);
        if (!c) pick[256*blockIdx.y+a]=out;
    }
}

__global__ void __launch_bounds__(256)
apply_cycles(const unsigned* __restrict__ prices, const unsigned* __restrict__ pick,
             uint16_t* __restrict__ perm, unsigned color) {
    const unsigned a=threadIdx.x, layer=blockIdx.y;
    uint16_t* p=perm+(layer<<12);
    pick+=256*layer;
    const unsigned id=pick[a];
    unsigned b=a;
    if (id!=~0u) {
        const unsigned next=successor(a,id);
        if (pick[next]==id && pick[successor(next,id)]==id) b=next;
    }
    const Order s=orientation(prices[(layer<<16)+256*a+b]&31u);
    const uint16_t* src=p+4*slot(b,color);
    const uint16_t x=src[s.a], y=src[s.b], z=src[s.c], w=src[s.d];
    __syncthreads();
    uint16_t* dst=p+4*slot(a,color);
    dst[0]=x; dst[1]=y; dst[2]=z; dst[3]=w;
}
#endif
} // namespace triples

// The K32 same-panel link couples both row chains at a single step.
// Choose both orders together. The other K32 neighbor is eight or
// twenty-four pairs away. It differs in bit 3, even across a boundary.
// Row edges flip bit 0, and K8 and K4 flip bits 2 and 1, respectively.
namespace coupled {
constexpr unsigned serial=16;
constexpr unsigned limit=255u*(2u*(124u+112u+32u+24u)+12u*serial);
static_assert(limit < (1u<<22));

CHAIN_HD unsigned pair_id(unsigned id, unsigned color) {
    const unsigned mix=((id^(id>>1)^(color>>1))&1u)<<3;
    return ((id&~3u)<<2) | mix | ((id&3u)<<1) | (color&1u);
}

#if defined(__CUDACC__) && TPOW_DUAL_PASSES
// The two warps build the two vectors of 24 prices, excluding the
// mutual link. Then each scores a 12 by 24 rectangle of the joint table.
// Only the 48 marginal prices and the two winners need shared storage.
__global__ void __launch_bounds__(64)
choose_orders(const uint8_t* __restrict__ costs, uint16_t* __restrict__ perm,
              unsigned color) {
    using namespace triples;
    constexpr unsigned mask=0xffffffffu;
    const unsigned h=threadIdx.x>>5, lane=threadIdx.x&31u;
    const unsigned layer=blockIdx.y, base=2u*pair_id(blockIdx.x,color);
    const unsigned q=base+h;
    uint16_t* p=perm+(layer<<12);
    const uint8_t* rows=costs+(layer<<24);
    const unsigned j=(lane>>2)&3u, i=lane&3u;
    const unsigned node=p[4*q+j];
    const unsigned u=4096u*node;
    unsigned outer=0, inside=0, mutual=0;
    if (lane<16) {
        const unsigned l=4*((q&~63u)|((q+62u)&63u));
        const unsigned r=4*((q&~63u)|((q+2u)&63u));
        outer=3u*(rows[u+p[l+i]]+rows[u+p[r+i]])
             +11u*(rows[u+p[l+((i+3)&3u)]]+rows[u+p[r+((i+1)&3u)]]);
        inside=rows[u+p[4*q+i]];
    } else if (layer<3) {
        const uint8_t* cols=rows+(4u<<24);
        const unsigned v=serial_neighbor(q,layer==2);
        if (v<1024u) outer=serial*cols[u+p[4*v+i]];
        outer+=4u*cols[u+p[4*(q^8u)+i]]+2u*cols[u+p[4*(q^4u)+i]];
        inside=cols[u+p[4*q+i]];
        // Both warps index this 4 by 4 matrix by (even,odd).
        mutual=cols[4096u*p[4*base+j]+p[4*base+4+i]];
    }
    outer+=__shfl_xor_sync(mask,outer,16);
    const Order s=orientation(lane<24 ? lane:0);
    const unsigned value=
          __shfl_sync(mask,outer,4*s.a)
        + __shfl_sync(mask,outer,4*s.b+1)
        + __shfl_sync(mask,outer,4*s.c+2)
        + __shfl_sync(mask,outer,4*s.d+3)
        + 35u*__shfl_sync(mask,inside,4*s.a+s.b)
        + 31u*__shfl_sync(mask,inside,4*s.b+s.c)
        + 34u*__shfl_sync(mask,inside,4*s.c+s.d)
        + 24u*__shfl_sync(mask,inside,4*s.d+s.a)
        + 16u*(__shfl_sync(mask,inside,16+4*s.a+s.c)
              +__shfl_sync(mask,inside,16+4*s.b+s.d));
    __shared__ unsigned marginal[2][24], win[2];
    if (lane<24) marginal[h][lane]=value;
    __syncthreads();
    unsigned key=~0u;
    const unsigned odd=marginal[1][lane<24 ? lane:0];
    if (layer<3) {
        // In lexicographic order, orientation(23-a) is the
        // complement of orientation(a). Reverse the four rows
        // of the second warp's distance table once.
        mutual=__shfl_xor_sync(mask,mutual,12*h);
        #pragma unroll
        for (unsigned a=0;a<12;++a) {
            const unsigned r=h ? 23-a:a;
            const Order t=orientation(a);
            const unsigned cross=
                  __shfl_sync(mask,mutual,16+4*t.a+s.a)
                + __shfl_sync(mask,mutual,16+4*t.b+s.b)
                + __shfl_sync(mask,mutual,16+4*t.c+s.c)
                + __shfl_sync(mask,mutual,16+4*t.d+s.d);
            const unsigned score=marginal[0][r]+odd+serial*cross;
            const unsigned candidate=(score<<10)|(r<<5)|lane;
            key=candidate<key ? candidate:key;
        }
    } else {
        // With no successor table the two minima are independent.
        key=(value<<10)|(h ? lane : (lane<<5));
    }
    key=__reduce_min_sync(mask,lane<24 ? key : ~0u);
    if (!lane) win[h]=key;
    __syncthreads();
    const unsigned pick=layer==3 ? win[h] : (win[0]<win[1] ? win[0]:win[1]);
    const Order t=orientation((pick>>(h?0:5))&31u);
    const unsigned idx=i==0 ? t.a : i==1 ? t.b : i==2 ? t.c : t.d;
    const unsigned chosen=__shfl_sync(mask,node,4*idx);
    if (lane<4) p[4*q+i]=uint16_t(chosen);
}
#endif
} // namespace coupled
// The W2..W4 traversals visit the eight groups in both orders. Their
// panels have the same direction on every visit. Moving a whole group
// preserves the row cycles and the fifteen internal K32 edges per lane.
namespace turns {
constexpr unsigned link_max = 32u*255u;
static_assert(7u*link_max < (1u<<16));
static_assert(16u*link_max < (1u<<17));

CHAIN_HD unsigned end_index(unsigned g, unsigned lane, bool reverse, bool last) {
    unsigned panel = 4u*g + ((reverse != last) ? 3u : 0u);
    return wire::logical(panel*128u + (last ? 96u : 0u) + lane);
}
CHAIN_HD unsigned both(const unsigned* m, unsigned u, unsigned v) {
    return m[8u*u+v]+m[8u*v+u];
}
// Each half has a specified center adjacent to the other half. Its
// outside endpoint pays one self transition at the turn. Use a
// lexicographic tie break on the four group numbers in traversal order.
CHAIN_HD unsigned half_key(const unsigned* m, const unsigned* ids, unsigned rank, bool right) {
    const auto t=triples::orientation(rank);
    const unsigned a=ids[t.a], b=ids[t.b], c=ids[t.c], d=ids[t.d];
    const unsigned score=both(m,a,b)+both(m,b,c)+both(m,c,d)+m[9u*d];
    const unsigned seq=right ? (a<<9)|(b<<6)|(c<<3)|d : (d<<9)|(c<<6)|(b<<3)|a;
    return (score<<12) | seq;
}
CHAIN_HD uint64_t combine(const unsigned* m, unsigned left, unsigned right) {
    const unsigned score=(left>>12)+(right>>12)+both(m,left&7u,(right>>9)&7u);
    return (uint64_t(score)<<24) | ((left&4095u)<<12) | (right&4095u);
}
CHAIN_HD unsigned source(uint64_t best, unsigned g) {
    return unsigned(best>>(3u*(7u-g)))&7u;
}
#if defined(__CUDACC__) && TPOW_TURN_PATH
// Each valid split contains group zero and three other groups on
// the left. The other 35 splits duplicate the same paths in reverse.
__global__ void __launch_bounds__(256)
score_turns(const uint8_t* __restrict__ costs, const uint16_t* __restrict__ perm,
            uint64_t* __restrict__ choices) {
    const unsigned tid=threadIdx.x, layer=blockIdx.y, split=blockIdx.x;
    uint64_t* out=choices+128u*layer+split;
    if (__popc(split)!=3) {
        if (!tid) *out=~uint64_t(0);
        return;
    }
    const unsigned mask=1u+2u*split;
    __shared__ unsigned m[64], ids[8], halves[8];
    if (tid<8) {
        unsigned set=(mask & (1u<<tid)) ? mask : (mask^255u);
        unsigned i=__popc(set & ((1u<<tid)-1u));
        ids[(set==mask ? 0u : 4u)+i]=tid;
    }
    const uint16_t* p=perm+layer*4096u;
    const uint8_t* col=costs+((layer+4u)<<24);
    const unsigned edge=tid>>2;
    unsigned sum=0;
#pragma unroll
    for (unsigned j=0; j<32; j+=4) {
        unsigned lane=j+(tid&3u);
        unsigned a=p[end_index(edge>>3,lane,layer==2,true)];
        unsigned b=p[end_index(edge&7u,lane,layer==2,false)];
        sum+=col[4096u*a+b];
    }
    sum+=__shfl_xor_sync(0xffffffffu,sum,1);
    sum+=__shfl_xor_sync(0xffffffffu,sum,2);
    if (!(tid&3u)) m[edge]=sum;
    __syncthreads();
    if (tid<64) {
        const unsigned r=tid&7u, base=(tid>>3)&3u;
        unsigned h=half_key(m,ids+4u*(tid>>5),6u*base+(r%6u),tid>=32);
#pragma unroll
        for (int bit=4; bit; bit/=2) {
            unsigned v=__shfl_xor_sync(0xffffffffu,h,bit);
            h=h<v?h:v;
        }
        if (!r) halves[tid>>3]=h;
    }
    __syncthreads();
    if (tid<32) {
        uint64_t val=combine(m,halves[tid&3u],halves[4u+((tid>>2)&3u)]);
#pragma unroll
        for (int bit=8; bit; bit/=2) {
            uint64_t v=__shfl_xor_sync(0xffffffffu,val,bit);
            val=val<v?val:v;
        }
        if (!tid) *out=val;
    }
}

// Read the complete old permutation before writing any of the new one.
__global__ void __launch_bounds__(256)
apply_turns(const uint64_t* __restrict__ choices, uint16_t* __restrict__ perm) {
    const unsigned tid=threadIdx.x, layer=blockIdx.x;
    __shared__ uint16_t original[4096];
    __shared__ uint64_t winner;
    uint16_t* p=perm+4096u*layer;
    if (tid<32) {
        uint64_t best=~uint64_t(0);
#pragma unroll
        for (unsigned i=0; i<128; i+=32) {
            uint64_t v=choices[128u*layer+tid+i];
            best=best<v?best:v;
        }
#pragma unroll
        for (int bit=16; bit; bit/=2) {
            uint64_t v=__shfl_xor_sync(0xffffffffu,best,bit);
            best=best<v?best:v;
        }
        if (!tid) winner=best;
    }
#pragma unroll
    for (unsigned j=tid; j<4096u; j+=256u) original[j]=p[j];
    __syncthreads();
#pragma unroll
    for (unsigned g=0; g<8; ++g) {
        const unsigned x=source(winner,g)*512u+tid;
        p[512u*g+tid]=original[x];
        p[512u*g+tid+256u]=original[x+256u];
    }
}
#endif
} // namespace turns


// Shortlists for an assignment of entire four-channel groups. Based
// on the two colors and centered costs of sean-regents 5e6947e7 and
// dadon 7477d806. Store one word per bucket, no dense cost matrix.
// Keep the orientation and cost with the bid. Drop open paths.
namespace market {
constexpr unsigned size=512, buckets=64, stride=size*(buckets+1);
constexpr unsigned rounds=40, levels=5, cap=(1u<<21)-1;
constexpr unsigned ext_bound=4u*255u*(2u*(11u+3u)+2u*16u);
static_assert(ext_bound<=65535 && ext_bound+cap*rounds*levels+256u < (1u<<30));
CHAIN_HD unsigned pos(unsigned slot,unsigned color) {
    return 2u*slot+((slot^color)&1u);
}
// Complete the two half-weight edges at turns as in akki-rock05
// 7b8d9311. Reconstruct the channel from the opposing K32 step.
CHAIN_HD unsigned adjacent(unsigned q,bool reverse,bool up) {
    const unsigned g=q>>7;
    const unsigned h=up ? (g==7 ? 7 : g+1) : (g ? g-1 : 0);
    return turns::end_index(h,q&14u,reverse,!(q&1u))>>2;
}
CHAIN_HD unsigned turn(unsigned r,unsigned i) {
    return (r+((r&4u)?4u-i:i))&3u;
}
CHAIN_HD unsigned arc(unsigned i) {
    return (0x18221f23u>>(i*8u))&255u;
}
CHAIN_HD unsigned local_price(const unsigned* edges,unsigned r) {
    unsigned v=0;
    for (unsigned i=0;i<4;i++)
        v+=arc(i)*edges[(turn(r,i)+((r&4u)?3u:0u))&3u];
    return v;
}
CHAIN_HD unsigned from(unsigned key) {return (key>>3)&511u;}
CHAIN_HD unsigned bucket(unsigned id) {return (id>>4)*2u+(id&1u);}
CHAIN_HD unsigned pack(unsigned price,unsigned id,unsigned r) {
    return price*4096u+8u*id+r;
}
struct Rank {
    unsigned a=~0u,b=~0u,pick=0;
    CHAIN_HD void add(unsigned cost,unsigned key) {
        const unsigned more=cost<a?a:cost;
        b=more<b?more:b;
        if (cost<a) { a=cost;pick=key; }
    }
    CHAIN_HD unsigned bid(unsigned id,unsigned eps) const {
        const unsigned gap=b-a;
        return ((gap>=cap-eps?cap:gap+eps)<<9)|id;
    }
};
// Each node either owns one incoming edge, or has no predecessor.
// Propagate the missing successor and minimum index with each jump.
constexpr unsigned broken=1u<<9;
CHAIN_HD unsigned begin(unsigned id,unsigned key,bool assigned) {
    const unsigned source=assigned?from(key):id;
    return (source<<16)|(assigned?0u:broken)|(source<id?source:id);
}
CHAIN_HD unsigned jump(unsigned a,unsigned b) {
    const unsigned i=a&511u,j=b&511u;
    return (b&0xffff0000u)|((a|b)&broken)|(i<j?i:j);
}
#if defined(__CUDACC__) && TPOW_MARKET
// Weighted sums of 16 distances, as u16 pairs of the even and the odd bytes.
struct LapSum { unsigned e[4], o[4]; };
__device__ __forceinline__ void lap_add(LapSum& s, const uint4& v, unsigned w) {
    const unsigned x[4] = {v.x, v.y, v.z, v.w};
    #pragma unroll
    for (int i = 0; i < 4; ++i) {
        s.e[i] += w * (x[i] & 0x00ff00ffu);
        s.o[i] += w * ((x[i] >> 8) & 0x00ff00ffu);
    }
}
__device__ __forceinline__ uint4 lap_row16(const uint8_t* table, unsigned row, unsigned tid) {
    return reinterpret_cast<const uint4*>(table + size_t(row) * 4096u)[tid];
}
// Table index of source row v. Thread v / 16 writes entry v; the lanes of a warp write adjacent words.
__device__ __forceinline__ unsigned lap_spread(unsigned v) { return ((v & 15u) << 8) | (v >> 4); }

__global__ void __launch_bounds__(256)
make_offers(const uint8_t* __restrict__ dist, const uint16_t* __restrict__ perm,
            unsigned* __restrict__ scratch,unsigned color) {
    __shared__ uint2 link[4096];
    const unsigned t=threadIdx.x, l=blockIdx.y;
    const auto* rows=dist+(l<<24);
    const auto* cols=dist+((4u+l)<<24);
    const auto* p=perm+(l<<12);
    auto* out=scratch+l*stride;
    unsigned src[2][4], premium[2][8];
    #pragma unroll
    for (unsigned n=0;n<2;++n) {
        const unsigned q=pos(2u*t+n,color);
        unsigned edges[4];
        #pragma unroll
        for (unsigned j=0;j<4;++j) src[n][j]=p[4u*q+j];
        #pragma unroll
        for (unsigned j=0;j<4;++j)
            edges[j]=rows[src[n][j]*4096u+src[n][(j+1u)&3u]];
        unsigned low=~0u;
        #pragma unroll
        for (unsigned r=0;r<8;++r) {
            premium[n][r]=local_price(edges,r);
            low=min(low,premium[n][r]);
        }
        #pragma unroll
        for (unsigned r=0;r<8;++r) premium[n][r]-=low;
    }
    #pragma unroll 1
    for (unsigned k=0;k<16;++k) {
        const unsigned dest=blockIdx.x*16u+k, q=pos(dest,color);
        const unsigned prev=(q&~63u)|((q+62u)&63u);
        const unsigned next=(q&~63u)|((q+2u)&63u);
        const unsigned other=triples::serial_neighbor(q,l==2);
        LapSum sum[4]={};
        #pragma unroll
        for (unsigned j=0;j<4;++j) {
            const auto a=lap_row16(rows,p[4*prev+j],t), b=lap_row16(rows,p[4*next+j],t);
            lap_add(sum[(j+1)&3],a,11);
            lap_add(sum[(j+3)&3],b,11);
            lap_add(sum[j],a,3);
            lap_add(sum[j],b,3);
            if (l<3) {
                lap_add(sum[j],lap_row16(cols,p[4*(q^1u)+j],t),16);
                if (other!=1024)
                    lap_add(sum[j],lap_row16(cols,p[4*other+j],t),16);
                else {
                    const unsigned up=adjacent(q,l==2,true);
                    const unsigned down=adjacent(q,l==2,false);
                    lap_add(sum[j],lap_row16(cols,p[4*up+j],t),8);
                    lap_add(sum[j],lap_row16(cols,p[4*down+j],t),8);
                }
            }
        }
        #pragma unroll
        for (unsigned b=0;b<16;++b) {
            const unsigned w=b>>2, sel=b&2?0x7632u:0x5410u;
            unsigned h[4];
            #pragma unroll
            for (unsigned j=0;j<4;++j) h[j]=b&1?sum[j].o[w]:sum[j].e[w];
            link[256*b+t]=make_uint2(__byte_perm(h[0],h[1],sel),__byte_perm(h[2],h[3],sel));
        }
        __syncthreads();
        #pragma unroll
        for (unsigned n=0;n<2;n++) {
            const unsigned id=2*t+n;
            unsigned ext[4][4];
            #pragma unroll
            for (unsigned j=0;j<4;j++) {
                const auto v=link[lap_spread(src[n][j])];
                ext[0][j]=v.x&65535u; ext[1][j]=v.x>>16;
                ext[2][j]=v.y&65535u; ext[3][j]=v.y>>16;
            }
            unsigned key=~0u;
            #pragma unroll
            for (unsigned r=0;r<8;r++) {
                unsigned c=premium[n][r];
                #pragma unroll
                for (unsigned j=0;j<4;j++) c+=ext[j][turn(r,j)];
                key=min(key,pack(c,id,r));
            }
            // The orientation with zero premium costs at most ext_bound.
            if (id==dest) out[buckets*size+dest]=key;
            #pragma unroll
            for (unsigned d=4;d;d>>=1) key=min(key,__shfl_xor_sync(0xffffffffu,key,d));
            if (!(t&7)) out[bucket(id)*size+dest]=key;
        }
        __syncthreads();
    }
}

__global__ void __launch_bounds__(512)
match(const unsigned* __restrict__ scratch,uint16_t* __restrict__ perm,unsigned color) {
    __shared__ unsigned price[size], bids[size], taken[size];
    __shared__ uint16_t old[size][4];
    __shared__ int change[size];
    const unsigned t=threadIdx.x, l=blockIdx.y;
    const unsigned* in=scratch+l*stride+t;
    uint16_t* p=perm+(l<<12)+4u*pos(t,color);
    #pragma unroll
    for (unsigned j=0;j<4;j++) old[t][j]=p[j];
    unsigned offer[buckets];
    #pragma unroll
    for (unsigned j=0;j<buckets;j++) offer[j]=in[j*size];
    const unsigned stay=in[buckets*size];
    price[t]=bids[t]=0;
    unsigned choice=stay;
    #pragma unroll 1
    for (unsigned level=0;level<levels;level++) {
        const unsigned eps=256u>>(level*2);
        unsigned owner=size;
        taken[t]=0;
        __syncthreads();
        #pragma unroll 1
        for (unsigned it=0;it<rounds;it++) {
            if (!taken[t]) {
                Rank top;
                #pragma unroll
                for (unsigned j=0;j<buckets;j++) {
                    const unsigned k=offer[j], x=from(k);
                    top.add(x==t?~0u:(k>>12)+price[x],k);
                }
                top.add((stay>>12)+price[t],stay);
                choice=top.pick;
                atomicMax(&bids[from(choice)],top.bid(t,eps));
            }
            __syncthreads();
            const unsigned v=bids[t];
            if (v) {
                if (owner!=size) taken[owner]=0;
                owner=v&511u;
                taken[owner]=1;
                price[t]+=v>>9;
                bids[t]=0;
            }
            const unsigned count=__syncthreads_count(owner==size);
            if (count<=(level+1<levels?8u:0u)) break;
        }
    }
    // A winning bidder keeps its own key until it loses its item.
    // After nine jumps a component of at most 512 slots has either
    // seen its missing edge or identified its smallest cycle member.
    bids[t]=begin(t,choice,taken[t]!=0);
    change[t]=0;
    __syncthreads();
    #pragma unroll 1
    for (unsigned j=0;j<9;j++) {
        const unsigned a=bids[t],b=bids[a>>16];
        __syncthreads();
        bids[t]=jump(a,b);
        __syncthreads();
    }
    const unsigned tag=bids[t], leader=tag&511u;
    if (!(tag&broken)) atomicAdd(&change[leader],int(choice>>12)-int(stay>>12));
    __syncthreads();
    const unsigned result=(!(tag&broken) && change[leader]<0)?choice:stay;
    #pragma unroll
    for (unsigned j=0;j<4;j++) p[j]=old[from(result)][turn(result&7u,j)];
}
#endif
} // namespace market

} // namespace chain_exchange
#undef CHAIN_HD

#pragma once
#include <stdint.h>
#include "schedule.cuh"
#include "mill.h"

namespace row_record {
using U=uint32_t;
using I=int32_t;
constexpr U origin=tpow_schedule::kRows*4096u;
constexpr U storage=tpow_schedule::kRows*16u*sizeof(int16_t);
static_assert(origin%128==0 && tpow_schedule::kRows%16==0);
static_assert(256*128==32768 && 256*127<32768);
// A partial dot and its row correction together are bounded by
// 4096*(255*255+128*128). The offset leaves ample range for saturation.
static_assert(0x3f41000u+4096u*(255u*255u+128u*128u) < (1u<<31));
#ifdef __CUDACC__
#define ROW_FN __host__ __device__ __forceinline__
#else
#define ROW_FN inline
#endif
// Eight neighboring lanes at each column tile form one 32-byte sector.
ROW_FN constexpr U address(U row,U tile) {
    return ((row/16)*16+tile)*8+row%8;
}
ROW_FN constexpr U pack(I a,I b) {return (U(a)&65535u)|(U(b)<<16);}
static_assert(int16_t(0xffff8000u)==-32768 && (I(0x80000000u)>>16)==-32768);
ROW_FN constexpr I first(U p) {return int16_t(p);}
ROW_FN constexpr I second(U p) {return I(p)>>16;}
#undef ROW_FN
#ifdef __CUDACC__
struct Pair{U x,y;};
template<int D> __device__ __forceinline__ U flip(U v){
    U peer;
    asm volatile("shfl.sync.bfly.b32 %0, %1, %2, 0x1f, 0xffffffff;"
                 : "=r"(peer):"r"(v),"n"(D));
    return peer;
}
template<unsigned F>
struct Sum {
    I x=0,y=0;
    __device__ __forceinline__ void push(U i,U a,U b,U c,U d){
        I t=i?y:x;
        if constexpr(mill::xs(F)) {
            t=__dp4a(I(a),0x01010101,t);
            t=__dp4a(I(b),0x01010101,t);
            t=__dp4a(I(c),0x01010101,t);
            t=__dp4a(I(d),0x01010101,t);
        } else {
            U v=__dp4a(a,0x01010101u,U(t));
            v=__dp4a(b,0x01010101u,v);
            v=__dp4a(c,0x01010101u,v);
            t=I(__dp4a(d,0x01010101u,v));
        }
        if(i)y=t;else x=t;
    }
    __device__ __forceinline__ void publish(int8_t* out,U row,U tile)const{
        // Shift each lane's 64-byte sum into [0,16320]. Each half
        // of the four-lane reduction stays below 65536, so ordinary
        // addition cannot carry into the other row. Undo 4*8192.
        constexpr int off=mill::xs(F)?8192:0;
        U v=pack(x+off,y+off);
        v+=flip<1>(v);
        v+=flip<2>(v);
        if((threadIdx.x&3)==0)
            reinterpret_cast<U*>(out+origin)[address(row,tile)]=v^0x80008000u;
    }
};
// A four-lane group fetches 16 partial sums for each of two rows.
// The four loads per warp each cover one contiguous 128-byte span.
// All writers of a record finish before the consuming layer starts.
struct Four{U v[4];};
__device__ __forceinline__ Four fetch(const int8_t* x,U row){
    U tid=threadIdx.x;
    U r=row+16*(tid/32)+(tid%32)/4;
    auto* p=reinterpret_cast<const U*>(x+origin)+address(r,tid&3);
    Four result;
    #pragma unroll
    for(U i=0;i<4;i++)
        asm volatile("ld.global.nc.u32 %0, [%1];":"=r"(result.v[i]):"l"(p+32*i));
    return result;
}
template<unsigned F> __device__ __forceinline__ Pair reduce(Four q){
    I a=0,b=0;
    #pragma unroll
    for(U i=0;i<4;i++){
        U v;
        asm volatile("mov.b32 %0, %1;":"=r"(v):"r"(q.v[i]));
        a+=first(v); b+=second(v);
    }
    a+=I(flip<1>(a)); b+=I(flip<1>(b));
    a+=I(flip<2>(a)); b+=I(flip<2>(b));
    return {mill::init(F,U(a)),mill::init(F,U(b))};
}
template<unsigned F> __device__ __forceinline__ Pair load(const int8_t* x,U row) {
    if constexpr(mill::ws(F))return {mill::offset(F),mill::offset(F)};
    else return reduce<F>(fetch(x,row));
}
#endif
}

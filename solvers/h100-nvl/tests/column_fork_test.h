// Compile using the extraction command in memory/README.md. Model
// both CUDA streams and check the cross-launch barrier condition.
#include <cstdint>
#include <cassert>
#include <cstdio>
#include <string>
#include <cstddef>
#include <algorithm>
#include <numeric>
#include <random>
#include <array>
#define TPOW_D4_K_WEIGHT 16
#define TPOW_PAR32_PARC4_ACTIVE 1
#define TPOW_JOINT_K 1
#define TPOW_SIDE_TOPO 2
#define TPOW_TAIL_FUSE 1
#define TPOW_SEARCH_ARCS 35,31,34,24
#define TPOW_QB8_WAVES 1
#define CK(A) do { assert(!(A)); } while(0)
using cudaStream_t=int;
static std::string log_calls;
constexpr size_t matrix=1u<<24;
struct Temp { uint32_t bar_sync[4*64]; } temp;
struct State {
    int side_mid=2,input_ready=3,mid_done=4;
    bool fork_ok=false,par32_one_ok=true,par32_all4_ok=true,par32_two_ok=true;
    int8_t raw_w[matrix*4];
    struct Layer { int8_t* w; } layers[5];
    uint16_t row_popc[4096*7],perm[4096*4];
    uint8_t dist[matrix*7];
    Temp* pc4_ws=&temp;
};
static State S{};
static int cudaEventRecord(int e,int st) {
    if (e==3) { assert(st==1);log_calls+='F'; }
    else { assert(e==4 && st==2); log_calls+='D'; }
    return 0;
}
static int cudaStreamWaitEvent(int st,int e,int z) {
    assert(!z);
    if (e==3) { assert(st==2);log_calls+='W'; }
    else { assert(e==4 && st==1);log_calls+='J'; }
    return 0;
}
static int cudaMemsetAsync(void* a,int v,size_t n,int st) {
    assert(a==temp.bar_sync && v==0 && n==sizeof(temp.bar_sync) && st==1);
    log_calls+='Z';return 0;
}
static int cudaGetLastError() {return 0;}
namespace tpow_parc4 {
void column_rows(int st,int8_t* src,int8_t* dst,uint16_t* ones) {
    assert(st==(S.fork_ok?2:1) && src==S.raw_w+matrix && dst==S.layers[2].w);
    assert(ones==S.row_popc+4*4096);
    log_calls+='T';
}
void bmma_dist_128x128_and_4096(int st,int8_t* w,uint8_t* d,uint16_t* ones) {
    assert(st==(S.fork_ok?2:1) && w==S.layers[2].w && d==S.dist+4*matrix);
    assert(ones==S.row_popc+4*4096);
    log_calls+='C';
}
template<int... Params>
void par32_parc4_d4_persistent_kernel(int st,uint8_t* d,Temp* w,uint16_t* p,int off) {
    constexpr int param[]={Params...};
    static_assert(param[6]==11 && param[7]==4 && param[8]==7);
    assert(st==1 && d==S.dist && w==S.pc4_ws && p==S.perm && !off);
    log_calls+=char('0'+param[9]);
}
template<int... Params>
void launch_par32_parc4(uint8_t* d,Temp* w,uint16_t* p,bool a,bool b,int st) {
    assert(st==1 && d==S.dist && w==S.pc4_ws && p==S.perm &&
           a==S.par32_all4_ok && b==S.par32_two_ok);
    log_calls+='A';
}
}
static int simulate(int st) {
    // INSERT_ASSIGNMENT
#endif
    }
    return 0;
}
int main() {
    static int8_t column_space[3*matrix];
    S.layers[2].w=column_space;
    for (int i=0;i<8;i++) {
        S.par32_one_ok=i>0;
        S.par32_all4_ok=(i&4)!=0;
        S.par32_two_ok=(i&6)!=0;
        S.fork_ok=S.par32_all4_ok && (i&1);
        log_calls.clear();
        assert(simulate(1)==0);
        assert(log_calls==(!i?"":S.fork_ok?"FWTCDZ1J2":"TCA"));
    }
    std::mt19937 rnd(399);
    unsigned phases=0;
    for (unsigned ROUNDS=1;ROUNDS<=24;ROUNDS++) {
        unsigned phase=0,count=0;
        std::array<unsigned,32> x{},order;
        std::iota(order.begin(),order.end(),0);
        auto arrive=[&](){
            std::shuffle(order.begin(),order.end(),rnd);
            for (unsigned i:order) {
                assert(x[i]==phase);
                x[i]^=1;
                if (++count==32) {count=0;phase=x[i];}
            }
            phases++;
        };
        for(unsigned r=0;r<ROUNDS;r++) {arrive();arrive();arrive();}
        arrive();
        constexpr int Part=2;
        // INSERT_SENSE
        assert(!count && phase==local_sense);
        x.fill(local_sense);
        for(unsigned r=0;r<31;r++) arrive();
    }
    std::printf("8 assignment launch paths, %u layer barriers OK\n",phases);
}

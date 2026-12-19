// Offline correctness check only. Build as described in memory/README.md.
#include <algorithm>
#include <array>
#include <cassert>
#include <numeric>
#include <set>
#include <immintrin.h>
#define main reference_main
#include "../../../tools/cuda-host-test/host_test.cu"
#undef main
#include "wire_layout.h"
#include "fluxrail.cuh"
#include "ballast.cuh"
using namespace std;
using namespace tpow_schedule;
using Path=array<int,4096>;
using Line=array<unsigned,4>;
using Bytes=vector<int8_t>;
using flux::Packet;
static unsigned graph[256*256], raw[256*256];
static unsigned distance_bits(const void *x,const void *y,unsigned bytes,bool code=false) {
    auto a=(const char*)x,b=(const char*)y;
    auto total=_mm512_setzero_si512();
    for(unsigned k=0;k<bytes;k+=64){
        auto d=_mm512_xor_si512(_mm512_loadu_si512(a+k),_mm512_loadu_si512(b+k));
        if(code) d=_mm512_xor_si512(d,_mm512_and_si512(_mm512_slli_epi32(d,1),_mm512_set1_epi8(0x54)));
        total=_mm512_add_epi64(total,_mm512_popcnt_epi64(d));
    }
    return _mm512_reduce_add_epi64(total);
}
// Reconstruct the parent N order, including endpoint guards and lagged DP.
static Path neurons(const Bytes& w) {
    Path result;
    #pragma omp parallel for
    for(int start=0;start<4096;start+=1024){
        vector<unsigned> d(1024*1024);
        for(int i=0;i<1024;i++)for(int j=0;j<i;j++)
            d[1024*i+j]=d[1024*j+i]=distance_bits(&w[4096*(start+i)],&w[4096*(start+j)],4096);
        unsigned limit=0,win=~0u;array<int,1024> path{};
        for(int s=0;s<32;s++){
            array<int,1024> p;bool used[1024]={};unsigned n=0,hot=0,lag=0;
            int a=32*s;
            for(int i=0;i<1024;i++){
                p[i]=a;used[a]=true;auto row=&d[1024*a];
                if(i)n+=row[p[i-1]];
                if(i&1)hot+=row[p[i-1]];
                if(i>=8)lag+=row[p[i-8]];
                int key=1<<30;
                for(int j=0;j<1024;j++)if(!used[j]) key=min(key,1024*clamp((int(row[j])-15744)>>2,0,255)+j);
                a=key%1024;
            }
            if(!s)limit=n;
            unsigned score=6*(n+lag)+hot;
            if(n<=limit && score<win){win=score;path=p;}
        }
        constexpr int inf=1<<29;
        array<int,64> prev{},now; unsigned char from[256][64];
        auto edge=[&](int i,int j){return int(d[path[i]*1024+path[j]]);};
        auto at=[](int i,int pose,int k){return i+((pose+(pose<4?k:4-k))&3);};
        for(int i=0;i<1024;i+=4){
            now.fill(inf);
            for(int pose=0;pose<8;pose++){
                if(pose && (!i||i==1020))continue;
                for(int prior=0;prior<8;prior++){
                    int n=0,old=0,h=0;
                    for(int k=!i;k<4;k++){
                        int v=edge(k?at(i,pose,k-1):at(i-4,prior,3),at(i,pose,k));
                        old+=edge(i+k-1,i+k);n+=v;if(k&1)h+=v;
                    }
                    if(n>old)continue;
                    for(int two=0;two<8;two++){
                        int v=prev[two*8+prior]+6*n+h;
                        if(i>=8)for(int k=0;k<4;k++)v+=6*edge(at(i-8,two,k),at(i,pose,k));
                        int t=prior*8+pose;
                        if(v<now[t]){now[t]=v;from[i/4][t]=two;}
                    }
                }
            }
            prev=now;
        }
        int state=min_element(prev.begin(),prev.end())-prev.begin();assert(prev[state]<inf);
        for(int i=1020;i>=0;i-=4){
            for(int k=0;k<4;k++)result[start+i+k]=start+path[at(i,state%8,k)];
            state=8*from[i/4][state]+state/8;
        }
    }
    assert(set<int>(result.begin(),result.end()).size()==4096);
    return result;
}
static Path route(int layer,const Bytes& w,const Path& source,Path& dest) {
    vector<uint8_t> vectors(4096*4096);
    #pragma omp parallel for
    for(int i=0;i<4096;i++)for(int k=0;k<4096;k++)
        vectors[k/16*65536+i*16+k%16]=w[i*4096+source[wire::logical(k)]];
    #pragma omp parallel for schedule(dynamic,4)
    for(int p=0;p<256;p++)for(int q=0;q<=p;q++){
        auto a=&vectors[65536*p],b=&vectors[65536*q];
        auto v=distance_bits(a,b,65536);
        raw[256*p+q]=raw[256*q+p]=v;
        graph[256*p+q]=graph[256*q+p]=v+distance_bits(a,b,65536,true);
    }
    array<array<int,256>,65> trial;array<unsigned,65> score{};
    #pragma omp parallel for
    for(int s=0;s<=64;s++){
        bool seen[64]={};Packet last{};
        for(int i=0;i<64;i++){
            pair<unsigned,int> best{~0u,0};
            for(int m=0;m<64;m++)if(!seen[m])for(int j=0;j<24;j++){
                if(s==64?(i!=m||j):(!i&&m!=s))continue;
                unsigned v=flux::cost(graph,last,flux::orbit(m,j),i!=0);
                // GPU breaks ties per lane then by code; two lines per lane.
                best=min(best,make_pair(v,m*24+j));
            }
            int m=best.second/24;assert(!seen[m]);seen[m]=true;
            last=flux::orbit(m,best.second%24);score[s]+=best.first;
            int k=4*i;for(unsigned p:{last.a,last.b,last.c,last.d})trial[s][k++]=p;
        }
        unsigned total=0;
        for(int h:{1,2,4})for(int i=h;i<256;i++)total+=graph[trial[s][i]*256+trial[s][i-h]];
        assert(total==score[s]);
    }
    int s=64;for(int j=0;j<64;j++)if(score[j]<score[s])s=j;
    auto& line=trial[s];assert(set<int>(line.begin(),line.end()).size()==256);
    printf("W%d joint %u -> %u",layer,score[64],score[s]);
    for(int h:{1,2,4}){
        unsigned before=0,after=0;
        for(int i=h;i<256;i++){
            before+=raw[i*256+i-h];after+=raw[256*line[i]+line[i-h]];
        }
        printf(" K%d %u -> %u",16*h,before,after);
    }
    puts("");
    Path g{};
    for(int t=0;t<256;t++){
        int p=line[t];unsigned r=flux::router(t);
        assert(p/4==line[t/4*4]/4);
        for(int i=0;i<16;i++){
            int k=flux::channel(p,i);assert(k==int(wire::logical(16*p+i)));
            dest[k]=16*t+i;g[flux::channel(t,i)]=source[k];
        }
        for(unsigned y=0;y<384;y++){
            unsigned row=y%192;
            unsigned a=act_offset_tile(0,y/192)+(row&~63u)*128+(wire::xvec<64>((row&63u)&~8u,0)^r)+(row&8)*64;
            assert(a==act_offset(t/8,y&~63u)+wire::xvec<64>(y%64,t%8));
        }
    }
    return g;
}
int main(int argc,char**argv){
    assert(argc==2);
    for(unsigned m=0;m<64;m++){
        set<Line> poses;
        for(unsigned i=0;i<24;i++){
            auto t=flux::orbit(m,i);Line a{t.a,t.b,t.c,t.d};poses.insert(a);
            if(i)sort(a.begin(),a.end());
            for(unsigned k=0;k<4;k++)assert(a[k]==4*m+k);
        }
        assert(poses.size()==24);
    }
    for(unsigned x=0;x<256;x++)assert(flux::rails(0x01010101u*x)==0x01010101u*(x^((x<<1)&0x54)));
    auto js=slurp(argv[1]);uint8_t seed[32];parse_hex_bytes(json_string(js,"seed"),seed,32);
    auto sw=tpow::seed_words(seed);vector<Bytes> w(6);vector<vector<unsigned>> b(6);
    Path p[6],g[6],dst[6];
    for(int l=0;l<=5;l++){
        int n=l==5?32:4096,k=l?4096:64;
        w[l].resize(k*n);b[l].resize(n);
        prg_fill(sw,tpow::stream_w(l),0,k*n,(uint8_t*)w[l].data());
        prg_fill(sw,tpow::stream_b(l),0,4*n,(uint8_t*)b[l].data());
        iota(p[l].begin(),p[l].end(),0);if(l && l<5)p[l]=neurons(w[l]);
        for(int j=0;j<4096;j++)dst[l][j]=wire::packed(j);
        if(l>=2&&l<=4)g[l]=route(l,w[l],p[l-1],dst[l-1]);
        else g[l]=l?p[l-1]:p[l];
    }
    for(int l=0;l<=5;l++){
        int n=l==5?32:4096,k=l?4096:64;
        Bytes packed(w[l].size());
        #pragma omp parallel for
        for(int t=0;t<n;t++)for(int j=0;j<k;j++)packed[t*k+j]=w[l][p[l][t]*k+g[l][wire::logical(j)]];
        w[l].swap(packed);
    }
    size_t pos=find_key_value(js,"digests",0,js.size());
    for(int i=0;i<8;i++){
        pos=js.find('{',pos);auto end=find_matching(js,pos,'{','}');
        auto u=json_u64(js,"unit",pos,end);auto expect=json_string(js,"digest",pos,end);pos=end+1;
        Bytes x(16*64),in(16*64);prg_fill(sw,tpow::STREAM_X,u*32,x.size(),(uint8_t*)in.data());
        for(unsigned j=0;j<x.size();j++)x[j]=in[wire::logical(j)];
        for(int l=0;l<6;l++){
            int n=l==5?32:4096,k=l?4096:64;Bytes y(n*16);
            #pragma omp parallel for
            for(int t=0;t<n;t++)for(int r=0;r<16;r++){
                int sum=0;
                #pragma omp simd reduction(+:sum)
                for(int j=0;j<k;j++)sum+=int(x[r*k+j])*w[l][t*k+j];
                y[r*n+(l==5?t:dst[l][t])]=tpow::q(sum,b[l][p[l][t]]);
            }
            x.swap(y);
        }
        uint8_t digest[16];tpow::unit_digest(seed,u,x.data(),x.size(),digest);
        assert(hex(digest,16)==expect);printf("routed %llu %s OK\n",(unsigned long long)u,expect.c_str());
    }
}

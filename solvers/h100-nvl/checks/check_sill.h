// CPU-only tests. Compare the two activation layouts, then follow each
// input plane and each shared slot for the complete main launch.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../sill.h"
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <algorithm>
#include <cassert>
#include <vector>
#include <array>
using namespace tpow_schedule;
using U=unsigned;
namespace m=sill;
using L=unsigned long long;
void bootstrap(){
    std::vector<bool> a(m::span*192*4096),b(m::capacity);
    auto mark=[](std::vector<bool>& q,U o){
        assert(!(o%16));
        for(U j=0;j<16;j++){assert(!q.at(o+j));q[o+j]=true;}
    };
    for(U bid=0;bid<112;bid++)for(U k=0;k<16;k++)for(U r=0;r<192;r++)for(U h=0;h<2;h++){
        U n=(bid/2)%8,channel=256*k+n*32+h*16;
        U row=m::prefix+2*(bid/16)+bid%2;
        U x=m::src(bid,k,r,h),y=m::plane(bid,k)+m::boot(r,h);
        U p=128*(r/64)*64+64*(channel%128/64)*64+(r%64)*64+channel%64;
        assert(x==act_offset(channel/128,row*192)+(p^((p>>3)&48)));
        U q=32*r+16*h;
        assert(y==m::plane(bid,k)+(q^((q>>3)&16)));
        mark(a,x-m::prefix*192*4096);mark(b,y);
    }
    assert(std::count(a.begin(),a.end(),true)==int(a.size()));
    assert(std::count(b.begin(),b.end(),true)==int(a.size()));
    for(U i=0;i<112*24;i++)assert(b[i*6144]==(i%24/8!=1));
    std::array<bool,6144> seen{};
    for(U tid=0;tid<384;tid++)for(U y=0;y<2;y++)for(U b0=0;b0<8;b0++){
        U r=tid/32*16+tid%32/4+8*y,q=r*32+8*(tid%4)+b0;
        U pos=m::lane(tid)+y*256+b0;
        assert((q^((q>>3)&16))==pos&&!seen.at(pos));seen[pos]=true;
        for(U n=0;n<8;n++)for(U k=0;k<16;k++){
            U physical=256*k+n*32+8*(tid%4)+b0;
            U stripe=256*k+n*32+(b0/4)*16+(b0%4/2)*8+2*(tid%4)+b0%2;
            assert(slip::source(stripe)==wire::logical(physical));
        }
    }
    assert(std::count(seen.begin(),seen.end(),true)==6144);
    printf("PASS %zu bootstrap bytes, %u stripe coordinates, %u live bytes\n",a.size(),6144*128,m::capacity);
}
struct Plane {U row,k;};
struct Weight {U col,k;};
void geometry() {
    bool done[1056][16]{};
    L stages=0,stores=0,weights=0,activations=0,packets=0;
    for(U b=0;b<112;b++){
        Plane history[24],xs[2];Weight ws[2];
        for(auto& p:history)p={~0u,~0u};
        for(U k=0;k<16;k++)history[(m::plane(b,k)/6144)%24]={160+2*(b/16)+b%2,k};
        for(U i=0;i<128;i++){
            U row=m::row(b,i),next=m::row(b,i+2),col=m::col(b,i),c=b/2%8;
            assert(row==160+14*(i/2)+2*(b/16)+b%2&&row<1056);
            assert(next==(row>=1042?row-882:row+14));
            assert(col<16&&col%8==c&&!done[row][col]);
            done[row][col]=true;
            unsigned mask=0;
            for(U t=0;t<16;t++){
                U k=m::step(b,i,t),s=t%2;
                assert(k<16&&!(mask&(1u<<k)));mask|=1u<<k;
                assert(m::in(i,t)%6144==0&&m::in(i,t)<3*m::bank);
                if(m::sendx(i,t)){xs[s]=history[m::in(i,t)/6144];activations++;}
                if(m::sendw(i,t)){ws[s]={col,k};weights++;}
                assert(xs[s].row==row&&xs[s].k==k&&ws[s].col==col&&ws[s].k==k);
                U pkt=m::packet(b,i,t);
                assert(pkt%2==s&&pkt/2%8==c&&pkt/16==m::step(b,i,t/2));
                if(b%2==s)packets++;
                for(U d=b/16*16;d<(b/16+1)*16;d++){
                    if(d%2==b%2)assert(m::row(d,i)==row&&m::step(d,i,t)==k);
                    if(d/2==b/2)assert(m::col(d,i)==col&&m::step(d,i,t)==k&&m::packet(d,i,t)==pkt);
                }
                if(s){
                    U y=m::out(i,t);
                    assert(y<3*m::bank&&y%6144==0&&y==m::in(i+2*(1-(i&1)),t/2));
                    assert(y+6144<=3*m::bank);
                    history[y/6144]={next,pkt/16};stores++;
                }
                stages++;
            }
            assert(mask==65535);
        }
    }
    for(U i=0;i<1056;i++)for(U n=0;n<16;n++)assert(done[i][n]==(i>=160));
    assert(stores==114688&&weights==112*(2048-2*63)&&activations==112*(2048-2*64));
    printf("PASS %llu stages, %llu X, %llu W, %llu packets, %llu plane writes\n",stages,activations,weights,packets,stores);
}
struct Graph {
    std::vector<std::vector<int>> children;
    std::vector<int> counts;
    int edges=0;
    int node() {children.emplace_back();counts.push_back(0);return int(counts.size())-1;}
    void edge(int a,int b) {if(a>=0){assert(b>=0 && a!=b);children.at(a).push_back(b);counts.at(b)++;edges++;}}
    void check(const std::vector<std::array<int,2>>& queries) {
        std::vector<int> live;
        int n=counts.size();
        for(int i=0;i<n;i++)if(!counts[i]) live.push_back(i);
        for(int i=0;i<int(live.size());i++)
            for(int d:children[live[i]])if(!--counts[d])live.push_back(d);
        assert((int)live.size()==n);
        // Group adjacent origins in a topological order. A bit is present
        // at a destination iff that origin has a directed path to it.
        std::vector<int> num(n);
        for(int i=0;i<n;i++)num[live[i]]=i;
        std::vector<std::vector<std::array<int,2>>> blocks((n+63)/64);
        for(auto q:queries) {
            int a=num[q[0]],b=num[q[1]];
            assert(a<b);
            blocks[a/64].push_back({a,b});
        }
        std::vector<uint64_t> bits(n);
        for(int offset=0;offset<n;offset+=64){
            auto& block=blocks[offset/64];
            if(block.empty())continue;
            int last=0;
            for(auto pair:block)last=std::max(last,pair[1]);
            std::fill(bits.begin()+offset,bits.begin()+last+1,0);
            for(int i=offset;i<=last;i++){
                if(i<offset+64)bits[i]|=uint64_t(1)<<(i-offset);
                if(bits[i])for(int d:children[live[i]]){
                    int j=num[d];if(j<=last)bits[j]|=bits[i];
                }
            }
            for(auto pair:block)if(!(bits[pair[1]]&(uint64_t(1)<<(pair[0]-offset)))){
                printf("missing dependency %d to %d\n",live[pair[0]],live[pair[1]]);
                fflush(stdout);abort();
            }
        }
    }
};
L events=0,edges=0,checks=0,hazards=0;
struct Entry {
    int post,ready,reuse;
    int begin[3],commit[3],finish[3],read[12],safe[12],arrive[12];
};
L publication=0,recycles=0,biasCount=0;
void window_check(U start){
    constexpr U M=2,N=8,B=M*N,steps=128,V=8;
    struct Turn {int publish[12],bias[12];};
    Graph g;
    std::vector<std::array<int,2>> must;
    auto need=[&](int a,int b){must.push_back({a,b});};
    std::vector<std::array<Entry,B>> st(steps);
    Turn turns[V][B];
    for(auto& state:turns)for(auto& v:state)for(U w=0;w<12;w++){
        v.publish[w]=g.node();
        v.bias[w]=g.node();
    }
    for(auto& state:st)for(auto& v:state){
        v.post=g.node();v.ready=g.node();v.reuse=g.node();
        for(int i=0;i<3;i++){
            v.begin[i]=g.node();v.commit[i]=g.node();v.finish[i]=g.node();
        }
        for(int i=0;i<12;i++){
            v.read[i]=g.node();v.safe[i]=g.node();v.arrive[i]=g.node();
        }
    }
    for(U b=0;b<B;b++){
        int last[12];std::fill(last,last+12,-1);
        auto follow=[&](U w,int next){g.edge(last[w],next);last[w]=next;};
        auto issue=[&](U t){
            if(t>=steps)return;
            auto& s=st[t][b];
            U i=start+t/16;

            follow(0,s.post);
            for(U d=0;d<B;d++){
                bool x=b%M==d%M,w=b/M==d/M;
                if(!x&&!w)continue;
                if(t>=2) {
                    g.edge(st[t-2][d].reuse,s.post);
                    need(s.post,st[t][d].reuse);
                }
                bool packet=w&&b%M==t%M;
                if(d==b||(x&&m::sendx(i,t%16))||(w&&m::sendw(i,t%16))||packet){
                    g.edge(s.post,st[t][d].ready);
                    if(t>=2)for(int j=0;j<3;j++)need(st[t-2][d].begin[j],s.post);
                }
                if(packet&&t>=2)for(U j=0;j<12;j++){
                    need(st[t-2][d].safe[j],s.post);
                    hazards++;
                }
            }
        };
        auto release=[&](U t,U j){
            auto& s=st[t][b];
            for(U w=4*j;w<4*j+4;w++){
                follow(w,s.arrive[w]);
                g.edge(s.arrive[w],s.reuse);
                if(w==0)last[w]=s.reuse;
            }
        };
        issue(0);
        for(U t=0;t<steps;t++){
            U k=t%16;auto& s=st[t][b];
            issue(t+1);
            for(U j=0;j<3;j++){
                for(U w=4*j;w<4*j+4;w++)follow(w,s.begin[j]);
                g.edge(s.ready,s.begin[j]);
                g.edge(s.begin[j],s.commit[j]);
                for(U w=4*j;w<4*j+4;w++) last[w]=s.commit[j];
            }
            if(k==15)g.edge(s.commit[2],s.begin[1]);
            for(U j=0;j<3;j++){
                // Retire the prior even stage before its deferred release.
                if(j==2 && (t&1)){
                    auto& prior=st[t-1][b];
                    g.edge(s.commit[j],prior.finish[j]);
                    for(U w=8;w<12;w++)last[w]=prior.finish[j];
                    release(t-1,j);
                }
                for(U w=4*j;w<4*j+4;w++){
                    // These generic packet reads have no implied inter-warp
                    // ordering from wait_group. All twelve arrivals matter.
                    follow(w,s.read[w]);
                    if(k==1)follow(w,turns[t/16][b].publish[w]);
                    follow(w,s.safe[w]);
                    need(s.read[w],s.reuse);
                    if(t+2<steps)need(s.safe[w],st[t+2][b].post);
                }
                if(j==2 && !(t&1))continue;
                g.edge(s.commit[j],s.finish[j]);
                for(U w=4*j;w<4*j+4;w++){
                    int retire=g.node();
                    follow(w,retire);
                    g.edge(s.finish[j],retire);
                }
                release(t,j);
            }
            if(k==15)for(U w=0;w<12;w++)
                follow(w,turns[t/16][b].bias[w]);
            for(U j=0;j<3;j++){
                need(s.finish[j],s.reuse);
                if(t+2<steps)need(s.finish[j],st[t+2][b].post);
            }
        }
    }
    // Follow the writer and every multicast destination of each
    // physical plane. Its old contents must be retired everywhere
    // before one of the twelve warps writes any part of that plane.
    // Reuse is immediate for the high bank and staggered for the lows.
    for(U b=0;b<B;b++){
        int writer[24];std::fill(writer,writer+24,-1);
        std::vector<U> reads[24];
        for(U t=0;t<steps;t++){
            U i=t/16,k=t%16;
            if(k==4)for(U w=0;w<12;w++){
                need(st[t][b].ready,turns[i][b].bias[w]);
                if(i){
                    need(turns[i-1][b].bias[w],st[t-4][b].safe[w]);
                    need(st[t-4][b].safe[w],st[t][b].post);
                }
                biasCount++;
            }
            if(m::sendx(start+i,k)){
                U id=m::in(start+i,k)/6144;
                if(writer[id]>=0){
                    U q=writer[id];
                    assert(q/16+1<V);
                    for(U w=0;w<12;w++){
                        auto f=turns[q/16+1][b].publish[w];
                        need(st[q][b].read[w],f);
                        need(f,st[t][b].post);
                        publication++;
                    }
                }
                reads[id].push_back(t);
            }
            if(t&1){
                U id=m::out(start+i,k)/6144;
                for(U q:reads[id])for(U d=b%2;d<B;d+=2)
                    for(U w=0;w<12;w++){
                        need(st[q][d].ready,st[t][b].read[w]);
                        recycles++;
                    }
                reads[id].clear();
                writer[id]=int(t);
            }
        }
    }
    g.check(must);
    events+=g.counts.size();edges+=g.edges;checks+=must.size();
}
#include <limits>
U code(const m::Route& r){return r.start+4*r.middle+16*r.late;}
void controller(){
    bool both[4][4]{},a[4][4]{},b[4][4]{};
    for(U j=0;j<4;j++){
        bool x[4]{},y[4]{};
        for(U g=0;g<4;g++){
            U r=m::first(j,g),s=m::second(j,g);
            assert(r<4&&s<4&&!x[r]&&!y[s]&&!a[g][r]&&!b[g][s]&&!both[r][s]);
            both[r][s]=x[r]=y[s]=a[g][r]=b[g][s]=true;
        }
        assert(slip::alt(2*j)!=slip::alt(2*j+1));
    }
    unsigned calls=0;
    for(U first:{2u,4u})for(U second:{1u,4u}){
        for(U route=0;route<32;route++){
            U f=route%first,s=route/4%second;
            bool last=bool(route/16);
            for(U wins=0;wins<16;wins++){
                m::Times t{};
                for(U i=0;i<8;i++)for(U g=0;g<4;g++){
                    bool good=(wins>>(i/2))&1;
                    auto& a=t.ms[i][g];
                    a[0]=m::first(i/2,g)%first==f&&good?4.9f:5.f;
                    a[1]=m::second(i/2,g)%second==s&&good?9.9f:10.f;
                    a[2]=slip::alt(i)==last&&good?5.1f:5.2f;
                }
                U wanted=__builtin_popcount(wins)>=3?f+4*s+16*last:0;
                assert(code(m::choose(t,first,second))==wanted);calls++;
                if(wins!=15)continue;
                for(auto& pass:t.ms)for(auto& grid:pass)for(auto& value:grid){
                    float saved=value;
                    for(float v:{0.f,-1.f,2000.f,std::numeric_limits<float>::infinity(),
                                  std::numeric_limits<float>::quiet_NaN()}){
                        value=v;
                        assert(!code(m::choose(t,first,second)));calls++;
                    }
                    value=saved;
                }
                for(auto& pass:t.ms)for(auto& grid:pass)for(auto& value:grid)
                    value=value==4.9f?4.99f:value==5.1f?5.19f:value==9.9f?9.99f:value;
                assert(!code(m::choose(t,first,second)));calls++;
            }
        }
    }
    printf("PASS orthogonal schedules and %u routing checks\n",calls);
}
int main(){
    controller();
    bootstrap();
    geometry();
    for(U i:{0u,4u,120u})window_check(i);
    printf("PASS %llu nodes, %llu edges, %llu orders with %llu packet, %llu publication, %llu anti-dependency and %llu bias checks\n",
        events,edges,checks,hazards,publication,recycles,biasCount);
}

// Offline checks. Every owner uses one 6 or 12 KiB activation contribution per
// K256 step. The scratch mapping and the alternate B weights agree at
// individual byte positions. The test is independent of the benchmark.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../weir.h"
#include <limits>
#include <cassert>
#include <cstdlib>
#include <cstdint>
#include <cstdio>
#include <algorithm>
#include <vector>
#include <array>
#include <utility>
#include <type_traits>
#include <cstring>
using namespace tpow_schedule;
using U=unsigned;
using L=unsigned long long;
template<U M,U R>void layout(){
    using m=weir::Plan<M,R>;
    constexpr U N=16/M;
    constexpr U B=M*16;
    unsigned char weights[4096]{};
    std::vector<unsigned char> scratch(16*192*B),regular(256*192);
    L verified=0;
    U copies=0;
    for(U k=0;k<4096;k++){
        U x=m::original(k);
        assert(x<4096&&!weights[x]++);
        assert(x==k/(4096/M)*(4096/M)+k/B%N*256+k/256%N*B+k%B);
        assert(wire::logical(x)==(x/64*64+(x/2%8)*8+(x/16%4)*2+x%2));
        for(U r=0;r<4096;r+=256){
            U n=r/256;
            U a=wire::address<32>(r,x);
            U b=wire::address<32>(r,k);
            assert(a/8192==weir::weight_plane(x,n)&&b/8192==weir::weight_plane(k,n));
            assert((a^b)%8192==0);
            copies++;
        }
    }
    for(U h=0;h<M;h++)for(U t=0;t<384;t++)for(U j=0;j<4;j++)for(U y=0;y<2;y++){
        U a=m::a_plane(t)+m::a_piece(h*R,j,y);
        U b=m::b_plane(t)+m::b_piece(j,y);
        U row=(t/32)*16+t%32/4+y*8;
        assert(!(a%16)&&a+16<=scratch.size());
        assert(!(b%16)&&b+16<=2*kActStride);
        for(U z=0;z<16;z++){
            U k=h*(4096/M)+j*64+t%4*16+z;
            U plane=h*N+j*64/B+(t%4*16)/B;
            U d=row*B+k%B;
            assert(a+z==plane*(B*192)+(d^(d/128%(B/16)*16)));
            assert(!scratch[a+z]++);
            U e=row%64*64+k%64;
            assert(b+z==j/2*kActStride+row/64*8192+j%2*4096+(e^(e/128%4*16)));
            if(!h)assert(!regular[192*128*(b/kActStride)+b%kActStride+z]++);
            for(U n=0;n<N;n++){
                U forward=plane*256+n*B+k%B;
                U logical=h*(4096/M)+256*n+64*j+8*(z/2)+2*(t%4)+z%2;
                assert(wire::logical(m::original(forward))==logical);
                verified++;
            }
        }
    }
    for(auto a:scratch)assert(a==1);
    for(auto a:regular)assert(a==1);
    printf("PASS %llu activation mappings and %u weight coordinates\n",verified,copies);
}
template<U M,U R>void coordinates(){
    using m=weir::Plan<M,R>;
    unsigned char filled[2][1056][16]{};
    L visits=0,sendx=0,sendw=0,touched=0,bytes=0,linger=0;
    for(U bid=0;bid<112;bid++){
        U prevX[2]{},prevW[2]{},bank[2]{};
        for(U it=0;it<m::visits;it++){
            U b=m::back(it),row=m::full(it,bid),col=m::column(it,bid);
            U group=it/(R*2*M),i=it%(R*2*M),u=i%R;
            U index=(i/R%2?R-1-u:u);
            assert(row==160+7*M*(group*R+index)+bid/16*M+bid%M);
            assert(col==bid/M%(16/M)+(i/R%M)*(16/M) && b==(i>=M*R));
            assert(row>=160&&row<1056&&col<16&&!filled[b][row][col]++);
            U off=m::page(it,bid);
            assert(off==(bid*R+index)*(192*M*256) && off+(192*M*256)<=R*112*(192*M*256));
            if(!(it%R))bank[col/(16/M)%2]=b*16+col;
            assert(bank[col/(16/M)%2]==b*16+col);
            bool got[16]{};
            for(U t=0;t<16;t++){
                U k=m::kpart(it,bid,t);
                U s=t%2;
                assert(k<16&&!got[k]);got[k]=true;
                if(i==M*R)assert(k/(16/M)==t/(16/M));
                U x=(b*1056+row)*16+k;
                U w=(b*16+col)*16+k;
                if(m::keepX(it,t)){assert(prevX[s]==x);linger++;}
                else {sendx++;bytes+=3072*M;}
                if(m::keepW(it,t)){assert(prevW[s]==w);linger++;}
                else {sendw++;bytes+=65536/M;}
                prevX[s]=x;prevW[s]=w;
                for(U z=0;z<16;z++){
                    U d=bid/16*16+z;
                    if(d%M==bid%M){
                        assert(m::full(it,d)==row&&m::kpart(it,d,t)==k);
                        touched++;
                    }
                    if(d/M==bid/M){
                        assert(m::column(it,d)==col&&m::kpart(it,d,t)==k);
                        touched++;
                    }
                }
                visits++;
            }
        }
    }
    for(auto& side:filled)for(U r=0;r<1056;r++)for(U n=0;n<16;n++)assert(side[r][n]==(r>=160));
    printf("M%u R%u PASS %llu steps, %llu membership checks, %llu X and %llu W requests, %llu retained stages, %llu MiB issued\n",M,R,visits,touched,sendx,sendw,linger,bytes>>20);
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
// Program order and the actual participants of each synchronization.
// In particular, an X read is complete at every destination before
// the source array is recycled. A successful prior empty wait is
// required even when a step retains one operand.
struct Phase {
    int post,full,release,issued[3],finish[3],begin[3];
};
struct Memory {
    int write[12],read[12],published[12],fenced[12];
};
L orders=0,nodes=0,edges=0,alias_checks=0;
template<U M,U R>void check_pass(U cluster) {
    using P=weir::Plan<M,R>;
    constexpr U D=P::per,V=4*D,T=V*16;
    Graph g;
    std::vector<std::array<int,2>> q;
    auto need=[&](int a,int b){q.push_back({a,b});};
    auto check_memory=[&](int a,int b){need(a,b);alias_checks++;};
    Phase st[T][16];
    Memory mem[V][16];
    int cross[V];
    for(auto& j:cross)j=g.node();
    for(auto& e:st)for(auto& s:e){
        s.post=g.node();s.full=g.node();s.release=g.node();
        for(int j=0;j<3;j++){
            s.begin[j]=g.node();s.issued[j]=g.node();s.finish[j]=g.node();
        }
    }
    for(auto& e:mem)for(auto& a:e)for(int w=0;w<12;w++) {
        a.write[w]=g.node();a.read[w]=g.node();
        a.published[w]=g.node();a.fenced[w]=g.node();
    }
    for(U b=0;b<16;b++){
        U bid=cluster*16+b;
        int last[12];std::fill(last,last+12,-1);
        auto then=[&](U w,int a){g.edge(last[w],a);last[w]=a;};
        auto post=[&](U t){
            if(t==T)return;
            U i=t/16,k=t%16;
            auto& s=st[t][b];
            then(0,s.post);
            for(U d=0;d<16;d++){
                bool x=b%M==d%M,w=b/M==d/M;
                if(!x&&!w)continue;
                if(t>=2){
                    g.edge(st[t-2][d].release,s.post);
                    need(s.post,st[t][d].release);
                }
                if(b==d||(x&&!P::keepX(i,k))||(w&&!P::keepW(i,k))){
                    g.edge(s.post,st[t][d].full);
                    if(t>=2)for(int j=0;j<3;j++){
                        need(st[t-2][d].begin[j],s.post);
                        need(st[t-2][d].finish[j],s.post);
                    }
                }
            }
        };
        post(0);
        for(U t=0;t<T;t++){
            U i=t/16,k=t%16;
            auto& s=st[t][b];
            post(t+1);
            for(U j=0;j<3;j++){
                for(U w=4*j;w<4*j+4;w++)then(w,s.begin[j]);
                g.edge(s.full,s.begin[j]);
                g.edge(s.begin[j],s.issued[j]);
                for(U w=4*j;w<4*j+4;w++)last[w]=s.issued[j];
            }
            if(k==15)g.edge(s.issued[2],s.begin[1]);
            auto retire=[&](U j,U q0){
                auto& old=st[q0][b];
                g.edge(s.issued[j],old.finish[j]);
                for(U w=4*j;w<4*j+4;w++){
                    int retired=g.node();then(w,retired);g.edge(old.finish[j],retired);
                    if(w==4*j)g.edge(retired,old.release);
                }
                if(!j)last[0]=old.release;
            };
            if(t&1)retire(2,t-1);
            if(i%D==0 && i!=0){
                if(k==1)for(U w=0;w<12;w++){
                    // Layer changes fence all earlier shared-bias
                    // accesses and publish the last group of A planes.
                    for(U j=i-2*R;j<i;j++)then(w,mem[j][b].fenced[w]);
                    if(P::back(i))for(U j=i-R;j<i;j++)then(w,mem[j][b].published[w]);
                    g.edge(last[w],cross[i]);
                }
                if(k==5)for(U w=0;w<12;w++){
                    int wait=g.node();g.edge(cross[i],wait);then(w,wait);
                }
            }
            if(i%R==0 && i%D!=0 && k==3){
                bool bank=i/R%M>=2;
                if(!P::back(i)||bank){
                    int sync=g.node();
                    for(U w=0;w<12;w++){
                        if(bank)for(U j=i-2*R;j<i-R;j++)then(w,mem[j][b].fenced[w]);
                        if(!P::back(i))for(U j=i-R;j<i;j++)then(w,mem[j][b].published[w]);
                        then(w,sync);
                    }
                }
            }
            retire(0,t);retire(1,t);
            if(t&1)retire(2,t);
            if(k==15)for(U w=0;w<12;w++){
                then(w,mem[i][b].read[w]);
                then(w,mem[i][b].write[w]);
            }
        }
        for(U i=0;i<V;i++){
            auto& a=mem[i][b];
            // Bias for each half or quarter lives until its final warp.
            for(U w=0;w<12;w++){
                check_memory(st[(i-i%R)*16+8][b].full,a.read[w]);
                U next=(i-i%R)+2*R;
                if(next<V){
                    check_memory(a.read[w],a.fenced[w]);
                    check_memory(a.fenced[w],st[next*16+8][b].post);
                }
            }
            if(!P::back(i)){
                for(U w=0;w<12;w++)check_memory(a.write[w],a.published[w]);
            }
            U turn=i-i%D;
            for(U k=0;k<16;k++){
                if(P::keepX(i,k))continue;
                U f=P::kpart(i,bid,k)/(16/M);
                if(P::back(i)){
                    U source=turn-D+f*R+(P::band(i)^((f&1)?R-1:0u));
                    assert(P::full(source,bid)==P::full(i,bid)&&!P::back(source));
                    for(U w=0;w<12;w++)
                        check_memory(mem[source][b].published[w],st[16*i+k][b].post);
                }
                if(turn+D>=V)continue;
                // The next output writing the same X location must wait
                // for all multicast recipients, including the farthest.
                U writer=turn+D+f*R+(P::band(i)^((f&1)?R-1:0u));
                if(P::back(i))assert(P::page(i,bid)==P::page(writer,bid));
                else assert(P::full(i,bid)==P::full(writer,bid));
                // For A -> B the final writers cover disjoint quarters.
                // All of them are behind the cluster acquire, so test
                // the earliest matching row group too.
                for(U d=b%M;d<16;d+=M)check_memory(st[16*i+k][d].full,cross[turn+D]);
                for(U w=0;w<12;w++)check_memory(cross[turn+D],mem[writer][b].write[w]);
            }
        }
    }
    for(U i=D;i<V;i+=D)assert(g.counts[cross[i]]==16*12);
    g.check(q);
    orders+=q.size();nodes+=g.counts.size();edges+=g.edges;
}
int main(){
    layout<2,1>();layout<4,1>();
    coordinates<2,1>();coordinates<2,2>();coordinates<4,1>();
    for(U c=0;c<4;c++)check_pass<2,1>(c);
    for(U c=0;c<4;c++)check_pass<2,2>(c);
    for(U c=0;c<2;c++)check_pass<4,1>(c);
    printf("PASS %llu nodes, %llu edges, %llu orders including %llu memory checks\n",nodes,edges,orders,alias_checks);
}

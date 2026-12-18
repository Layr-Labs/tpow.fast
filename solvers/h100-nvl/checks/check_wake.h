// Verify the ordering of the two ping-pong buffers across tile boundaries.
// A send is eligible once those parts of an asynchronous operation that
// can access its slots are retired. Joining peers has to be acyclic.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <cstdlib>
#include "../schedule.cuh"
#include <algorithm>
#include <array>
#include <cassert>
#include <vector>
#include <cstdio>
using namespace tpow_schedule;
using U=unsigned;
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
        // For long runs, test reachability with a forward walk capped at the destination.
        std::vector<int> num(n),mark(n,-1),work;
        for(int i=0;i<n;i++)num[live[i]]=i;
        int gen=0;
        for(auto q:queries){
            int a=q[0],b=q[1];assert(num[a]<num[b]);gen++;
            work.clear();work.push_back(a);mark[a]=gen;
            for(int j=0;j<int(work.size()) && mark[b]!=gen;j++)
                for(int d:children[work[j]])if(mark[d]!=gen&&num[d]<=num[b]){
                    work.push_back(d);mark[d]=gen;
                }
            if(mark[b]!=gen) {printf("missing dependency %d, %d to %d\n",gen,a,b);fflush(stdout);abort();}
        }
    }
};
using L=unsigned long long;
L events=0,edges=0,checks=0,reads=0;
constexpr U visits=4,steps=visits*16;
struct Region {
    int post,ready,release,w5;
    int first[3],last[3],consumed[3],put[3],reduced[3],copied[3],arrive[3];
};
template<U M,U N>
void protocol(U base,U firstTile) {
    constexpr U B=M*N;
    Region at[steps][B];
    std::vector<std::array<int,2>> must;
    Graph g;
    auto before=[&](int a,int b){must.push_back({a,b});};
    for(auto& r:at)for(auto& v:r){
        v.post=g.node();v.ready=g.node();v.release=g.node();
        v.w5=g.node();
        for(U j=0;j<3;j++){
            v.first[j]=g.node();v.last[j]=g.node();v.consumed[j]=g.node();
            v.put[j]=g.node();v.reduced[j]=g.node();v.copied[j]=g.node();
            v.arrive[j]=g.node();
        }
    }
    for(U b=0;b<B;b++){
        int group[3]={-1,-1,-1};
        auto emit=[&](U u,int d){g.edge(group[u],d);group[u]=d;};
        auto post=[&](U t) {
            if(t>=steps)return;
            Region& h=at[t][b];
            emit(0,h.post);
            auto tile=tile_at<M,N>(base+b,firstTile+t/16);
            auto tx=transfer<true>(tile,firstTile+t/16,t%16);
            U arrivals=0;
            for(U p=0;p<B;p++){
                bool x=b%M==p%M,w=b/M==p/M;
                if(!(x||w))continue;
                arrivals++;
                if(t>=2) {
                    g.edge(at[t-2][p].release,h.post);
                    // The previous empty phase was acquired before
                    // another round of arrivals at the same address.
                    if(t+2<steps)before(h.post,at[t][p].release);
                }
                if(p==b||(x&&tx.x)||(w&&tx.w)) {
                    g.edge(h.post,at[t][p].ready);
                    // No arrival can overlap a still-live previous use
                    // of the incoming readiness counter on a peer.
                    if(t>=2)for(U u=0;u<3;u++)
                        before(at[t-2][p].first[u],h.post);
                }
            }
            assert(arrivals==M+N-1);
        };
        auto release=[&](U t,U u){
            Region& r=at[t][b];
            emit(u,r.arrive[u]);g.edge(r.arrive[u],r.release);
            if(u==0)group[u]=r.release;
        };
        auto read=[&](U t,U u){
            Region& r=at[t][b];
            emit(u,r.reduced[u]);
            g.edge(r.reduced[u],r.copied[u]);
            emit(u,r.copied[u]);release(t,u);
            before(r.put[u],r.reduced[u]);
            if(t+2<steps){
                for(U p=0;p<B;p++)if(b%M==p%M||b/M==p/M)
                    before(r.copied[u],at[t+2][p].post);
            }
            ++reads;
        };
        post(0);
        for(U t=0;t<steps;t++){
            U k=t%16;
            auto& r=at[t][b];
            if(k!=0)post(t+1);
            for(U u=0;u<3;u++){
                emit(u,r.first[u]);g.edge(r.ready,r.first[u]);
                if(k==0 && t) {
                    emit(u,at[t-1][b].reduced[u]);
                    g.edge(at[t-1][b].reduced[u],at[t-1][b].copied[u]);
                }
                emit(u,r.last[u]);
                if(k==0 && t) {
                    auto& last=at[t-1][b];
                    emit(u,last.copied[u]);
                    release(t-1,u);
                    before(last.put[u],last.reduced[u]);
                    before(r.first[u],last.reduced[u]);before(last.reduced[u],r.last[u]);
                    before(r.last[u],last.copied[u]);
                    for(U p=0;p<B;p++)if(b%M==p%M||b/M==p/M)
                        before(last.copied[u],at[t+1][p].post);
                    ++reads;
                }
            }
            if(k==0)post(t+1);
            if(k==15)g.edge(r.last[2],r.first[1]);
            for(U u=0;u<3;u++){
                if(u==2) {
                    if(!(t&1))continue;
                    emit(u,at[t-1][b].consumed[u]);
                    release(t-1,u);
                }
                if(k==15 && u==2){
                    // After the upper K128 reads of group two, W5 can enter.
                    int upper=g.node();emit(u,upper);g.edge(upper,r.w5);
                    before(r.last[2],r.w5);
                }
                emit(u,r.consumed[u]);
                if(k==15) {
                    int projection=g.node();emit(u,projection);g.edge(r.w5,projection);
                    emit(u,r.put[u]);
                    before(r.consumed[u],r.put[u]);before(r.w5,r.put[u]);
                    if(t>=16)before(at[t-16][b].put[u],r.w5);
                } else release(t,u);
            }
            for(U u=0;u<3;u++){
                before(r.consumed[u],r.release);
                if(t+2<steps)before(r.consumed[u],at[t+2][b].post);
            }
        }
        for(U u=0;u<3;u++)read(steps-1,u);
    }
    g.check(must);events+=g.counts.size();edges+=g.edges;checks+=must.size();
}
int main(){
    for(U i:{0u,30u,62u,94u,124u}){
        protocol<2,8>(0,i);
        protocol<2,4>(112,i);
        protocol<1,2>(0,i);
        protocol<1,2>(8,i);
    }
    assert(reads==5*28*visits*3);
    printf("PASS %llu nodes, %llu edges, %llu required orders, %llu reduction reads\n",
           events,edges,checks,reads);
}

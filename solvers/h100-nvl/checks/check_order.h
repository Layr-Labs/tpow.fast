// Offline C++17 liveness model for one cluster of each shape.
// Model the issue warp, all consumer orders, slot reuse, and epilogues.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../window.cuh"
#include <cassert>
#include <cstdio>
#include <vector>
namespace {
namespace v=window;
using Id = unsigned;
struct Graph {
    struct Edge { Id to, next; };
    std::vector<Id> first, indegree;
    std::vector<Edge> edges{{0,0}};
    explicit Graph(Id n) : first(n), indegree(n) {}
    void before(Id a, Id b) {
        assert(a < first.size() && b < first.size());
        edges.push_back({b,first[a]});
        first[a] = Id(edges.size()-1);
        ++indegree[b];
    }
    bool has(Id a, Id b) const {
        for (Id e=first[a]; e; e=edges[e].next)
            if (edges[e].to==b) return true;
        return false;
    }
    // Consider the possible orders of independent completions. A cycle
    // of prerequisites would prevent progress irrespective of warp speed.
    void check() {
        std::vector<Id> available;
        for (Id n=0; n<first.size(); ++n) if (!indegree[n]) available.push_back(n);
        for (Id j=0; j<available.size(); ++j)
            for (Id e=first[available[j]]; e; e=edges[e].next)
                if (--indegree[edges[e].to]==0) available.push_back(edges[e].to);
        assert(available.size()==first.size());
    }
};
unsigned long long retained=0,nodes=0,edges=0,releases=0,epilogues=0,lookahead=0;
unsigned long long copies=0,reductions=0;
unsigned long long routed=0;
// N==1 covers the horizontal pair and also the vertical eight-block
// border. The last physical 16-block cluster uses two independent
// eight-block graphs and a common final drain.
template<unsigned N,bool Head,bool Vertical=false>
void check() {
    static_assert(!Vertical || (N==1 && !Head));
    constexpr Id L=Head || N==1?3:4;
    enum Event : Id {
        Issue,Ready,Submit0,Done0=Submit0+L,Return0=Done0+L,Empty=Return0+L,
        Quant0,NumEvents=Quant0+L,
        Submit1=Submit0+1,SubmitLast=Submit0+L-1,DoneLast=Done0+L-1,
        ReturnLast=Return0+L-1
    };
    using Q=v::Plan<N>;
    constexpr Id C=2*N, span=Q::steps, steps=span*Q::runs;
    constexpr Id extra=steps*C*NumEvents;
    // Each projection uses an upper retirement, load and three read waits.
    Graph g(extra+(Head?5*C*128:0)+Q::runs-1);
    g.edges.reserve(steps*C*NumEvents*3);
    auto id=[](unsigned k,unsigned b,Id ev) {return (k*C+b)*NumEvents+ev;};
    Id next=extra;
    unsigned normal[2]{},groups[C]{};
    for(unsigned k=0;k<steps;++k) {
        unsigned p=k%span,run=k/span,t=p%16,s=t&1;
        assert(((t>>1)&1)==(normal[s]++&1));
        if(run && !p) {
            Id join=next++;
            for(unsigned b=0;b<C;++b) {
                for(unsigned w=0;w<L;++w) g.before(id(k-1,b,Quant0+w),join);
                g.before(join,id(k,b,Issue));
            }
        }
        for(unsigned b=0;b<C;++b) {
            Id z=id(k,b,0);
            auto local=[&](Id from,Id to){g.before(z+from,z+to);};
            if(k)g.before(id(k-1,b,Issue),z+Issue);
            if(k>=2) {
                g.before(id(k-2,b,Empty),z+Issue);
                assert(g.has(id(k-2,b,Empty),z+Issue));
            }
            if(p>=2) {
                if(t==1) {
                    // Warp zero has released K15 and its next copy
                    // precedes the end of conversion. In the projection
                    // kernel Quant0 is the turn after the bulk read wait.
                    g.before(id(k-2,b,Return0),z+Issue);
                    g.before(z+Issue,id(k-2,b,Quant0));
                    ++routed;
                } else g.before(id(k-2,b,Quant0),z+Issue);
            }
            if(p+1<span) {
                g.before(id(k+1,b,Issue),z+Submit0);
                ++lookahead;
            }
            if(t==15) {
                local(SubmitLast,Submit1);
                g.before(id(k-1,b,ReturnLast),z+DoneLast);
            }
            Id ready=0;
            if(Head && t==15) {
                Id up=next++;ready=next++;
                g.before(z+SubmitLast,up);
                g.before(id(k-1,b,ReturnLast),up);
                g.before(up,ready);g.before(up,z+DoneLast);
                assert((groups[b]++&1)==((p>>4)&1));
                ++copies;
            }
            for(unsigned w=0;w<L;++w) {
                local(Ready,Submit0+w);
                if(p)g.before(id(k-1,b,w==L-1 && t==15?Id(SubmitLast):Quant0+w),z+Submit0+w);
                local(Submit0+w,Done0+w);
                if(t==14 && w==2)g.before(id(k+1,b,SubmitLast),z+DoneLast);
                if(t==15)++epilogues;
                if(Head && t==15) {
                    Id read=next++;
                    g.before(ready,read);g.before(z+Done0+w,read);
                    g.before(read,z+Return0+w);
                    assert(g.has(ready,read) && g.has(read,z+Return0+w));++reductions;
                } else local(Done0+w,Return0+w);
                local(Return0+w,Quant0+w);
            }
            for(Id w=1;w<L;++w)local(Return0+w,Return0);
            unsigned count=0;
            for(unsigned d=0;d<C;++d) {
                if(b/2!=d/2 && b%2!=d%2)continue;
                ++count;
                // Horizontal sharing makes every activation partner
                // a prerequisite. A weight-only partner is absent
                // from the dependency set at a retained step.
                if((N==1 && !Vertical) || b%2==d%2 || v::fresh(p))g.before(id(k,d,Issue),z+Ready);
                g.before(z+Return0,id(k,d,Empty));
            }
            assert(count==N+1);
            ++releases;
        }
    }
    assert(next==g.first.size());
    for(unsigned k=0;k<steps;++k) for(unsigned b=0;b<C;++b) {
        const Id z=id(k,b,0);
        unsigned p=k%span;
        for(Id w=1;w<L;++w)assert(g.has(z+Return0+w,z+Return0));
        assert(g.has(z+Ready,z+SubmitLast));
        if(p>=16 && p%16==1) {
            assert(g.has(id(k-2,b,Return0),z+Issue));
            assert(g.has(z+Issue,id(k-2,b,Quant0)));
        }
        for(unsigned d=0;d<C;++d) {
            if(b/2!=d/2 && b%2!=d%2)continue;
            assert(g.has(z+Return0,id(k,d,Empty)));
            if(g.has(id(k,d,Issue),z+Ready))continue;
            // A weight-only peer need not contribute either transfer
            // on the first two steps. Its empty wait has nonetheless
            // finished before receiving a new combined return.
            assert((N!=1 || Vertical) && p>=16 && p%16<2 && p+1<span);
            Id prev=id(k-1,d,0);
            assert(g.has(id(k,d,Issue),prev+Submit0));
            assert(g.has(prev+Submit0,prev+Done0));
            assert(g.has(prev+Return0,id(k-1,b,Empty)));
            assert(g.has(id(k-1,b,Empty),id(k+1,b,Issue)));
            assert(g.has(id(k+1,b,Issue),z+Submit0));
            assert(g.has(z+Submit0,z+Done0));
            assert(g.has(z+Done0,z+Return0));
            ++retained;
        }
    }
    for(unsigned b=0;b<C;++b) {
        assert(groups[b]==128*unsigned(Head));
    }
    g.check();
    nodes+=g.first.size();edges+=g.edges.size()-1;
}
}
int main() {
    check<1,false,true>();check<1,false>();check<4,false>();check<8,false>();
    check<1,true>();check<4,true>();check<8,true>();
    assert(epilogues==(24*3+24*4+6*3)*128 && retained==2*24*127*2+2*124*2);
    assert(copies==26*128 && reductions==26*3*128);
    assert(routed==2*24*127+6*124);
    std::printf("PASS %llu events, %llu edges, %llu releases, %llu epilogues, %llu issues in advance, %llu retention witnesses, %llu W5 loads, %llu reductions, %llu boundary posts\n",
                nodes,edges,releases,epilogues,lookahead,retained,copies,reductions,routed);
}

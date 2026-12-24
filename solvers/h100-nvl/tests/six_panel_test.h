// Host-only verification of the rolling two-section activation window.
// Order each reuse after all remaining readers, including the last
// users of the six weights retained by the next output.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include "../wire_layout.h"
#include <cassert>
#include <array>
#include <cstdio>
#include <vector>
#include <cstdint>
#include <algorithm>
using namespace tpow_schedule;
using Plan=TurnSix;
static uint64_t comparisons=0;

struct Graph {
    struct Node { int before=0; std::vector<unsigned> out; };
    std::vector<Node> nd;
    std::vector<uint64_t> ancestors;
    unsigned width=0;
    unsigned node() {
        nd.emplace_back();
        return unsigned(nd.size()-1);
    }
    void edge(unsigned i,unsigned j) {
        nd.at(i).out.push_back(j); nd.at(j).before++;
    }
    bool sort() {
        width=(unsigned(nd.size())+63u)/64u;
        ancestors.assign(nd.size()*width,0);
        std::vector<unsigned> ready;
        for(unsigned i=0;i<nd.size();i++) if(!nd[i].before) ready.push_back(i);
        for(unsigned k=0;k<ready.size();k++) {
            unsigned i=ready[k];
            const uint64_t* src=ancestors.data()+size_t(i)*width;
            for(unsigned j:nd[i].out) {
                uint64_t* dst=ancestors.data()+size_t(j)*width;
                for(unsigned q=0;q<width;q++) dst[q]|=src[q];
                dst[i/64]|=uint64_t(1)<<(i&63u);
                if(!--nd[j].before) ready.push_back(j);
            }
        }
        return ready.size()==nd.size();
    }
    bool ordered(unsigned i,unsigned j) const {
        ++comparisons;
        return ancestors[size_t(j)*width+i/64]&(uint64_t(1)<<(i&63u));
    }
};

struct Access {
    int value=-1;
    unsigned writer=0;
    std::vector<unsigned> live;
    bool write(const Graph& q,int a,unsigned b) {
        for(auto i:live) if(!q.ordered(i,b)) return false;
        live.clear(); value=a; writer=b;
        return true;
    }
    bool read(const Graph& q,int a,unsigned begin,unsigned end) {
        live.push_back(end);
        return value==a && q.ordered(writer,begin);
    }
};

struct Stage {
    unsigned issue,wait,full,join,w[2],x[3],signal[3],start[3],read[3];
    unsigned second[3],upper[3],lower[3];
    void init(Graph& q) {
        issue=q.node(); wait=q.node(); full=q.node(); join=q.node();
        for(auto& n:w) n=q.node();
        for(unsigned g=0;g<3;g++) {
            x[g]=q.node(); signal[g]=q.node();
            start[g]=q.node(); read[g]=q.node();
            // The high commit must precede the wait leaving one
            // group pending. Only the low half is then free.
            second[g]=q.node(); upper[g]=q.node(); lower[g]=q.node();
            q.edge(start[g],upper[g]); q.edge(upper[g],lower[g]);
            q.edge(lower[g],read[g]); q.edge(read[g],signal[g]);
            q.edge(signal[g],join);
        }
    }
};

// For independent 4 by 4 coordinates, build a directed graph of
// issue, completion, use and retirement. Reachability verifies the
// dependencies for every topological order, including unequal speeds.
static bool wave(unsigned visits,unsigned fault,bool split) {
    Graph q;
    const unsigned steps=16*visits;
    std::vector<Stage> events(steps*16);
    for(auto& p:events) p.init(q);
    auto at=[&](unsigned b,unsigned s)->Stage& {
        return events.at(s*16+b);
    };
    auto colrank=[](unsigned b,unsigned r){return Plan::rank(r,front_col(b));};
    auto rowrank=[](unsigned b,unsigned c){return Plan::rank(front_row(b),c);};
    for(unsigned s=0;s<steps;s++) for(unsigned b=0;b<16;b++) {
        const unsigned t=s%16,v=s/16;
        Stage& a=at(b,s);
        const bool window=t==15 || t<2;
        for(unsigned g=0;g<3;g++) {
            if(s) {
                Stage& p=at(b,s-1);
                // WG2 may queue the next odd step over an unfinished
                // even step in the main loop, then return both.
                if (g==2 && t>=3 && t<=13 && (t&1)) {
                    q.edge(p.start[g],a.start[g]);
                    q.edge(a.start[g],p.signal[g]);
                    q.edge(p.read[g],a.read[g]);
                } else q.edge(p.signal[g],a.start[g]);
                if (!g && t>0 && t<=14) q.edge(p.join,a.start[g]);
            }
            if(!window || t==15 || !v) q.edge(a.full,a.start[g]);
            if(t==14 && g!=2) q.edge(a.start[2],a.start[g]);
        }
        // The issuing lane waits for the required row and column
        // credits before loading. The other warps can move earlier.
        if(t>=2) {
            unsigned role=(t&1u);
            for(unsigned i=0;i<4;i++) {
                if(fault!=1 || t!=2) q.edge(at(rowrank(b,i),s-2).join,a.wait);
                if((front_row(b)>>1)==role) q.edge(at(colrank(b,i),s-2).join,a.wait);
            }
            q.edge(a.wait,a.issue);
            q.edge(a.issue,at(b,s-1).start[0]);
            q.edge(a.issue,a.full);
            q.edge(at(b,s-2).join,a.issue);
        }
        if(!window) {
            for(unsigned g=0;g<3;g++) {
                Stage& send=at(rowrank(b,g),s);
                q.edge(send.issue,send.x[g]);
                q.edge(send.x[g],a.full);
            }
        } else for(unsigned g=0;g<3;g++) {
            bool initial=!s && g<2;
            for(unsigned half=0;half<=unsigned(split);half++) {
                unsigned owner=initial ? g : ((g+1u)^(half*2u));
                Stage& send=at(rowrank(b,owner),s);
                unsigned post=half?send.second[g]:send.x[g];
                if(!initial) {
                    unsigned prev=s,old=0;
                    if(t==15 && g<2) { prev=s-1;old=g; }
                    else if(g<2) { prev=s-1;old=g+1; }
                    for(unsigned j=0;j<4;j++) {
                        Stage& p=at(rowrank(b,j),prev);
                        bool omit=(fault==2 && t==15 && g==2 && j==1 && !half);
                        if(fault==5 && half && g==1 && t==0 && j==0) omit=true;
                        if(!omit) q.edge(split && (!half || fault==6)?p.lower[old]:p.read[old],post);
                    }
                    // The sending group cannot enter the next step
                    // before finishing the second return.
                    Stage& p=at(rowrank(b,owner),prev);
                    q.edge(post,p.signal[old]);
                    // A low-half sender must also leave its wait
                    // before the second local join can finish.
                    if(split && !half) q.edge(post,p.read[old]);
                }
                if(fault!=7 || !half || t!=1 || g!=2)
                    q.edge(post,half?a.upper[g]:a.start[g]);
            }
        }
        if(!v || t>=3) for(unsigned i=0;i<2;i++) {
            const unsigned r=2u*(t&1u)+i;
            Stage& send=at(colrank(b,r),s);
            if(t==15 && i==1) {
                // Both central halves have been consumed by group 2.
                for(unsigned j=0;j<4;j++) if(fault!=3 || j!=0)
                    q.edge(at(colrank(b,j),s-1).read[2],send.w[i]);
                q.edge(send.w[i],at(colrank(b,r),s-1).signal[2]);
            } else if(t>2) q.edge(send.issue,send.w[i]);
            q.edge(send.w[i],a.full);
        }
        // A two-stage issue loop may not advance beyond the
        // activation it is about to wait on.
        if(t>=3) q.edge(at(b,s-2).read[0],a.issue);
        if(fault==4 && t==0) q.edge(a.join,a.start[2]);
    }
    if(!q.sort()) return false;
    // Before the return count can repeat a phase, the previous
    // issuer has already used the complete set of arrivals.
    for(unsigned s=16;s<steps;s++) for(unsigned b=0;b<16;b++) {
        unsigned t=s%16,v=s/16;
        if(t<14) for(unsigned lane=0;lane<7;lane++) {
            if(!front_sends(lane,t&1u)) continue;
            unsigned d=front_peer(b,front_row(b),lane);
            if(!q.ordered(at(d,s-14).wait,at(b,s).join)) return false;
        }
        if(t==14 && !q.ordered(at(colrank(b,3),s-15).w[1],at(b,s).read[2])) return false;
        if(t==14 || t==15 || t<2) for(unsigned g=0;g<3;g++) {
            if((t==1 && g!=0) || (t==14 && g==2) || (s+1==steps && g)) continue;
            auto next=Plan::next_step(t,g)+16*(v+Plan::next_turn(t,g));
            auto who=Plan::next_group(t,g);
            auto end=split?at(b,s).lower[g]:at(b,s).read[g];
            if(!q.ordered(at(rowrank(b,1+who),next-16).x[who],end)) return false;
            if(split && !q.ordered(at(rowrank(b,(1+who)^2u),next-16).second[who],at(b,s).read[g]))
                return false;
        }
    }
    for(unsigned b=0;b<16;b++) {
        std::array<Access,28> mem;
        for(unsigned s=0;s<steps;s++) {
            const unsigned t=s%16,v=s/16;
            Stage& a=at(b,s);
            // Recompute the required band independently.
            const unsigned k=(v&1u)?15u-t:t;
            for(unsigned i=0;i<2;i++) {
                unsigned first=Plan::weight(v,t,i);
                if(first+1>=14) return false;
                unsigned src=at(colrank(b,2u*(t&1u)+i),s).w[i];
                if(!v || t>=3) for(unsigned z=0;z<2;z++)
                    for(unsigned u=0;u<2;u++)
                        if(!mem[2*(first+z)+u].write(q,int(4*Plan::band(v,t)+2*i+z),src)) return false;
            }
            for(unsigned g=0;g<3;g++) {
                const unsigned p=Plan::section(v,t,g);
                const bool window=t<2 || t==15, cold=!s && g<2;
                if(p>=14) return false;
                for(unsigned half=0;half<2;half++) {
                    bool separate=split && window && half;
                    unsigned owner=!window || cold?g:((1u+g)^(separate?2u:0u));
                    Stage& send=at(rowrank(b,owner),s);
                    unsigned posted=separate?send.second[g]:send.x[g];
                    const int value=100+int(6u*s+2u*g+half);
                    if(!mem[2*p+half].write(q,value,posted)) return false;
                    unsigned begin=separate?a.upper[g]:a.start[g];
                    unsigned end=split && !half && (window||t==14)?a.lower[g]:a.read[g];
                    if(!mem[2*p+half].read(q,value,begin,end)) return false;
                }
                for(unsigned i=0;i<2;i++) for(unsigned z=0;z<2;z++) {
                    unsigned j=Plan::weight(v,t,i)+z;
                    for(unsigned u=0;u<2;u++)
                        if(!mem[2*j+u].read(q,int(4*k+2*i+z),a.start[g],a.read[g])) return false;
                }
            }
        }
    }
    return true;
}

// Check alternation in each independently armed barrier. In a
// four-block row, each input has a single issuer. An ordinary
// transfer contributes two 32 KiB weights except at a warm step 2.
static void phases() {
    unsigned reads[9]={},writes[9]={},mask=0;
    for(unsigned rank=0;rank<16;rank++) {
        const unsigned r=front_row(rank),c=front_col(rank);
        assert(Plan::rank(r,c)==rank);
        mask|=1u<<Plan::rank(r,c);
    }
    assert(mask==65535);
    for(unsigned s=0;s<2;s++) {
        unsigned votes[16]={};
        for(unsigned b=0;b<16;b++) for(unsigned lane=0;lane<32;lane++) {
            if(front_sends(lane,s)) {
                unsigned d=front_peer(b,front_row(b),lane);
                assert(votes[d]!=(votes[d]|(1u<<b)));
                votes[d]|=1u<<b;
            }
        }
        for(unsigned b=0;b<16;b++) {
            bool weight=front_row(b)/2==s;
            unsigned need=0;
            for(unsigned j=0;j<16;j++)
                if((j!=b && front_row(b)==front_row(j)) ||
                   (weight && front_col(b)==front_col(j))) need|=1u<<j;
            assert(votes[b]==need && __builtin_popcount(need)==(weight?7:3));
        }
    }
    unsigned long long regular=0,isolated=0,panels=0;
    for(unsigned v=0;v<10296;v++) {
        unsigned seen=0;
        for(unsigned t=0;t<16;t++) {
            const unsigned band=Plan::band(v,t);
            assert(band<16 && !(seen&(1u<<band)));
            seen|=1u<<band;
            assert((band^((v&1u)?14u:0u))==(t^(v&1u)));
            if(t<3&&v) for(unsigned i=0;i<2;i++) {
                assert(Plan::band(v-1,15-t)==band);
                assert(Plan::weight(v-1,15-t,i)==Plan::weight(v,t,i));
            }
            if(t>=3||!v) panels+=2;
            if(t<2 || t>=14) for(unsigned g=0;g<3;g++) {
                if((t==14 && g==2) || (t==1 && g!=0)) continue;
                unsigned next=v+Plan::next_turn(t,g);
                unsigned s=Plan::next_step(t,g),h=Plan::next_group(t,g);
                assert(h<3 && Plan::section(next,s,h)==Plan::section(v,t,g));
                assert(Plan::next_gate(t,g)==Plan::order(s,h));
                assert(next-unsigned(!s && h<2)==v);
                unsigned old=t==14?g:2u+(t==15?0u:3u+3u*t)+g;
                assert(s==(old<3?15u:old/3u-1u)&&old%3==h);
            }
            if(t<2 || t==15) {
                unsigned active=0;
                for(unsigned g=0;g<3;g++) {
                    const unsigned i=Plan::order(t,g);
                    assert(i<9u&&reads[i]++==v);
                    if(v || t || g==2u)
                        assert(writes[i]++==v-unsigned(t==0&&g<2u));
                    const unsigned u=Plan::section(v,t,g);
                    assert(u>=4u&&u<10u);
                    if(g==2u) assert(Plan::section(v,t,0)==u);
                    else assert(!(active&(1u<<u)));
                    active|=1u<<u;
                    ++isolated;
                }
            } else {
                unsigned bytes=0;
                for(unsigned b=0;b<16;b++) {
                    if(front_row(b)==1 && front_col(b)<3) bytes+=16384;
                    if(front_col(b)==1 && (front_row(b)>>1)==(t&1u) && !(v&&t==2)) bytes+=32768;
                }
                assert(bytes==49152u+(v&&t==2 ? 0u:65536u));
                ++regular;
            }
        }
        assert(seen==65535u);
    }
    assert(panels==32u+26u*10295u);
    printf("Six panels, %llu full X transfers, %llu single-group transfers, %llu weights per CTA\n",
           regular,isolated,panels);
}

// Test the box made of four sectors, the swizzled shared fragment
// origin and all descriptor increments with both directions.
static void fragments() {
    unsigned vectors=0;
    unsigned char pages[7]{};
    for(unsigned h=0;h<128;h++) {
        for(unsigned i=0;i<7;i++) pages[i]=(h>>i)&1u;
        for(unsigned k=0;k<88;k++) {
            const unsigned code=NestedY1::pack(k,pages);
            for(unsigned g=0;g<3;g++) {
                const unsigned start=NestedY1::store_sector(code,g);
                for(unsigned p=0;p<2;p++) for(unsigned j=0;j<2;j++) {
                    const unsigned sender=g==2;
                    unsigned base=NestedY1::slice(code,2*p+sender);
                    base+=16u*(g==1)+4u*j;
                    assert(base==start+p*256u+4u*j && base<7*512u);
                }
            }
        }
    }
    for(unsigned v=0;v<2;v++) for(unsigned t=0;t<16;t++) {
        for(unsigned g=0;g<3;g++) {
            int ax=int(Plan::section(v,t,g)*1024u);
            int b0=int(Plan::weight(v,t,0)*1024u);
            int bw=b0;
            for(unsigned i=0;i<8;i++) {
                if(i==4) {
                    ax+=254;
                    bw+=int(Plan::weight(v,t,1)*1024)-b0-1536;
                } else if (i) {
                    ax+=i%2?2:254;
                    bw+=512;
                }
                unsigned xa=Plan::section(v,t,g)*16384u+(i/4u)*8192u;
                unsigned wb=Plan::weight(v,t,i/4u)*16384u;
                assert((unsigned(ax)*16u==xa+16u*wire::mma_step<64,64>(i%4)));
                assert(unsigned(bw)*16u==wb+16u*wire::mma_step<32>(i%4));
                for(unsigned row=0;row<64;row++) for(unsigned j=0;j<2;j++) {
                    unsigned e=wire::xvec<64>(row,2u*(i%4)+j);
                    assert(e<8192 && xa+e<224*1024);
                    ++vectors;
                }
                for(unsigned row=0;row<256;row++) for(unsigned j=0;j<2;j++) {
                    unsigned e=wire::panel_byte<32>(row,32u*(i%4)+16u*j);
                    assert(e<32768 && wb+e<224*1024);
                    ++vectors;
                }
            }
        }
    }
    printf("Six panels, %u vectors and 128 X placements OK\n",vectors);
}

static void products() {
    uint32_t seq=33u;
    std::array<int,4096> x{},w{};
    auto byte=[&](){seq=seq*1664525u+1013904223u;return int(seq>>24u)-128;};
    for(unsigned n=0;n<8192;n++) {
        int64_t ref=0;
        for(unsigned k=0;k<x.size();k++) {
            x[k]=n<4?(n&1?127:-128):byte();
            w[k]=n<4?(n&2?127:-128):byte();
            ref+=int64_t(x[k])*w[k];
        }
        for(unsigned v=0;v<2;v++) {
            int acc=0x2a8000;
            for(unsigned t=0;t<16;t++) for(unsigned j=0;j<256;j++) {
                unsigned p=256u*Plan::band(v,t)+j;
                acc+=x[p]*w[p];
            }
            assert(acc-0x2a8000==ref);
        }
    }
    puts("Six panels, 16384 signed dot products OK");
}

// Count barrier phases of both halves for the nine requests.
// Use the first two senders only on the initial visit.
static void half_words() {
    unsigned reads[68]{},writes[68]{},issue[4]{};
    unsigned votes=0,copies=0;
    for(unsigned v=0;v<10296;v++) for(unsigned t:{0,1,15})
    for(unsigned g=0;g<3;g++) {
        const unsigned k=Plan::order(t,g);
        bool initial=!v && !t && g<2;
        for(unsigned h=0;h<2;h++) {
            const unsigned gate=30+20*h+k,ack=gate+9;
            assert(gate<68 && ack<68 && k<9 && ack!=49);
            unsigned sender=initial?g:(g+1u)^(2u*h);
            assert(sender<4 && reads[gate]++==v);
            issue[sender]++;
            copies++;
            if(initial) continue;
            assert(writes[ack]++==v-unsigned(t==0&&g<2u));
            for(unsigned r=0;r<4;r++) {
                unsigned row=Plan::rank(r,sender),mask=0;
                for(unsigned j=0;j<16;j++) if(front_row(j)==r) mask|=1u<<j;
                assert(front_col(row)==sender && (mask&(1u<<row)) && __builtin_popcount(mask)==4);
                votes+=4;
            }
        }
    }
    assert(copies==185328 && votes==16u*(copies-4u));
    printf("Bisected requests per row, %u copies, %u votes across four rows, senders %u %u %u %u OK\n",
           copies,votes,issue[0],issue[1],issue[2],issue[3]);
}

// Idealized window in tensor cycles. At step 14 the last group
// goes first. Hold the order 0,1,2 thereafter. Each K128 takes
// 512 cycles and the consumer uses the same slot two groups later.
// This does not predict actual transfer times or pipeline bubbles.
static int window(unsigned split,int round_trip) {
    int t=0,ready[2][2]{};
    for(unsigned i=0;i<11;i++) {
        unsigned s=i%2u;
        t=std::max(t,ready[s][0])+512;
        if(split) {
            t=std::max(t,ready[s][1]);
            ready[s][0]=t+round_trip;
        }
        t+=512;
        ready[s][1]=t+round_trip;
        if(!split) ready[s][0]=ready[s][1];
    }
    return t-11*1024;
}
static void horizon() {
    for(int t=0;t<=2560;t+=64) {
        assert(window(0,t)==5*std::max(0,t-1024));
        assert(window(1,t)==5*std::max(0,t-1536));
    }
    printf("Window model at 1152 cycles, %d then %d cycles exposed, at 1664 cycles, %d then %d OK\n",
           window(0,1152),window(1,1152),window(0,1664),window(1,1664));
}

int main() {
    half_words(); horizon();
    phases(); fragments(); products();
    for(bool split:{false,true}) {
        comparisons=0;
        for(unsigned n:{1u,2u,3u,4u,5u}) assert(wave(n,0,split));
        const auto checked=comparisons;
        unsigned limit=split?7:4;
        for(unsigned i=1;i<=limit;i++) assert(!wave(3,i,split));
        printf("Six panels with %u KiB copies, %llu ordering checks, 5 cluster graphs and %u negative controls OK\n",
               split?8u:16u,(unsigned long long)checked,limit);
    }
}

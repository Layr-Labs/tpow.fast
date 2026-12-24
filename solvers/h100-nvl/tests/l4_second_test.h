// Model a retained step-one transfer in one regular L4 cluster.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include "../schedule.cuh"
#include <array>
#include <bitset>
#include <cassert>
#include <cstdint>
#include <cstdio>

using namespace tpow_schedule;

namespace {
enum Event {
    // At the end of one regular visit
    Y3, READY0, X0, X1A, X1B, X2, W5, H0, H1, H2, HEAD_RETURN,
    // At the start of the next one
    START0, START1, START2, EARLY, EVEN, LAST, PACKET1, PACKET02, PACKET3,
    POST3, RECEIPT, FIRST2, READ0, READ1, READ2, RELEASE1, EVENTS
};
constexpr unsigned size=16*EVENTS;
using Bits=std::bitset<size>;
struct Cluster {
    std::array<Bits,size> deps{};
    static unsigned key(unsigned r,Event e) { return r*EVENTS+e; }
    void edge(unsigned s, Event a, unsigned d, Event b) { deps[key(d,b)].set(key(s,a)); }
    void close() {
        for (unsigned k=0;k<size;k++)
            for (unsigned i=0;i<size;i++) if (deps[i][k]) deps[i] |= deps[k];
        for (unsigned k=0;k<size;k++) assert(!deps[k][k]);
    }
    bool sees(unsigned r, Event e, unsigned s, Event a) const {
        return deps[key(r,e)][key(s,a)];
    }
};

// A predecessor means that its publication or read must precede
// the target. Remove one of the conditions in the negative controls.
void check(bool fan,bool join,bool send_both) {
    Cluster g{};
    unsigned votes[16]{}, paid[16]{};
    for (unsigned r=0;r<16;r++) {
        unsigned row=front_row(r),col=front_col(r);
        auto local=[&](Event a,Event b){ g.edge(r,a,r,b); };
        local(X1A,X1B);
        local(X0,H0);
        local(X1B,H1);
        local(X2,H2);
        // H0..H2 are the ends of the projections. The partial
        // launches of H2 and H1 precede the ends of X1B and START2.
        local(W5,X1B);
        local(W5,H0);
        local(W5,H1);
        local(W5,H2);
        local(H0,HEAD_RETURN);
        local(H1,HEAD_RETURN);
        local(H2,HEAD_RETURN);
        local(HEAD_RETURN,START0);
        local(join?HEAD_RETURN:H1,START1);
        local(H2,START2);
        local(READY0,START0);
        local(READY0,START1);
        local(READY0,START2);
        local(X1B,START2);
        local(START1,POST3);
        local(POST3,RECEIPT);
        local(POST3,PACKET3);
        local(START2,FIRST2);
        local(EARLY,FIRST2);
        local(FIRST2,PACKET02);
        local(START0,READ0);
        local(EVEN,READ0);
        local(EVEN,READ1);
        local(EARLY,READ1);
        local(LAST,READ1);
        local(LAST,READ2);
        local(RECEIPT,READ1);
        local(FIRST2,READ2);
        // The middle group waits on ready[1] before using step 1.
        // WG2 waits there before its second panel. Both wait for
        // the local expectation too, even if the data arrives first.
        local(POST3,READ1);
        local(POST3,READ2);
        local(READ0,RELEASE1);
        local(READ1,RELEASE1);
        local(READ2,RELEASE1);
        for (unsigned dst=0;dst<16;dst++) {
            if (r==dst || (fan && front_col(dst)==col))
                g.edge(r,X2,dst,W5); // conservative end of the upper panel
            if (front_row(dst)!=row) continue;
            g.edge(r,Y3,dst,READY0);
            if (col==1) g.edge(r,PACKET1,dst,EARLY);
            if (col==3) g.edge(r,PACKET3,dst,LAST);
            if (!(col&1u)) g.edge(r,PACKET02,dst,EVEN);
        }
        local(Y3,PACKET1);
        local(Y3,X0);
        local(RECEIPT,PACKET3);
        auto s=front_peer(r,row,unsigned(l4_return_lanes(1)>>(4*r))&15u);
        assert(front_row(s)==row && front_col(s)==1);
        g.edge(r,X1A,s,PACKET1);
        g.edge(r,X2,s,PACKET1);
        ++votes[s];
        for (unsigned l=0;l<8;l++) {
            const unsigned d=front_peer(r,row,l);
            if ((l4_low_lanes(r)>>l)&1u) {
                assert(front_row(d)==row && !(front_col(d)&1u));
                g.edge(r,X0,d,PACKET02);
                if (send_both) g.edge(r,X1B,d,PACKET02);
                votes[d]+=2;
            }
            if (front_sends(l,1u)) {
                ++paid[d];
                g.edge(r,HEAD_RETURN,d,RECEIPT);
            }
        }
    }
    g.close();
    unsigned missed=0,unsafe=0;
    for (unsigned r=0;r<16;r++) {
        const auto row=front_row(r),col=front_col(r);
        assert(votes[r]==(col==3u ? 0u : l4_vote_count(r)));
        assert(paid[r]==(row<2u ? 3u : 7u));
        for (auto h:{H0,H1,H2}) assert(g.sees(r,RELEASE1,r,h));
        assert(g.sees(r,RELEASE1,r,RECEIPT));
        for (unsigned s=0;s<16;s++) {
            if (front_row(s)!=row) continue;
            if (!(col&1u)) {
                assert(g.sees(r,PACKET02,s,X0));
                if (!g.sees(r,PACKET02,s,X1B)) ++missed;
            } else if (col==3u) {
                for (auto h:{H0,H1,H2}) if (!g.sees(r,PACKET3,s,h)) {
                    assert(s==r && row<2u && h!=H1);
                    ++unsafe;
                }
            } else {
                assert(g.sees(r,PACKET1,s,X1A));
                assert(g.sees(r,PACKET1,s,X2));
            }
            auto sender=front_col(s);
            auto packet=sender==1u ? PACKET1 : sender==3u ? PACKET3 : PACKET02;
            assert(g.sees(s,packet,s,Y3));
            // Three 64-row consumers. The halves are 96 rows each.
            if (!(sender&1u)) assert(g.sees(r,READ0,s,packet));
            assert(g.sees(r,READ1,s,packet));
            if (sender==1u) assert(g.sees(r,FIRST2,s,packet));
            if (sender==3u) assert(g.sees(r,READ2,s,packet));
        }
    }
    assert(bool(unsafe)==!join);
    assert(bool(missed)==!send_both);
}

void stripes() {
    constexpr unsigned slice=kXBytes/2u;
    static_assert(slice==12288u && kPanelBytes==57344u);
    constexpr Tile fixed={0,0,0u,0u,false,true,false,true};
    unsigned checked=0;
    for (unsigned v=1;v<264u*kLayerK;v++) {
        const auto tx=transfer<true>(fixed,v,1u);
        assert(tx.x && !tx.w && !tx.bias && tx.bytes==4*slice);
        for (unsigned r=0;r<16;r++) {
            const unsigned c=front_col(r),half=c>>1u;
            const unsigned start=half*kPanelBytes+(c&1u)*slice;
            const unsigned w5=kPanelBytes+16384u;
            const bool touches=(start+slice>w5 && start<w5+8192u);
            assert(touches==(c==3u));
            assert(start+slice<=kStageBytes);
            for (unsigned w=0;w<3;w++) {
                const unsigned a=half*kPanelBytes+w*8192u;
                const bool reads=a+8192u>start && a<start+slice;
                assert(reads==(w==1u || w/2u==(c&1u)));
            }
            ++checked;
        }
    }
    std::printf("Checked %u step-one packets and 8 cluster graphs with negative controls\n",checked);
}
}
int main() {
    for (unsigned k=0;k<8;k++) check(k&1u,k&2u,k&4u);
    stripes();
}

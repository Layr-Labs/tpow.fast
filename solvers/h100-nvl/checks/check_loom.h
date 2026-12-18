// Standalone C++17 check for a cooperative grid, with or without projection.
// Cover the pair of row records at the start of every accumulation, the
// entire matrix partition and all multicast sources and retained slots.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../row_record.cuh"
#include <cassert>
#include <cstdio>
#include <array>
#include <vector>
namespace {
using namespace tpow_schedule;
using U=unsigned;
using L=unsigned long long;
constexpr U rows=kRows/192;
static_assert(TPOW_KREUSE && TPOW_STATIONARY_W && TPOW_SIDE_TOPO==2 && rows==1056);
struct Coord { U row,col,base; };
Coord reference(U lane,U i) {
    if(lane<120) return {i*8+(lane/32)*2+lane%2,(lane%32)/2,(lane/32)*8};
    if(lane<128) return {i*8+6+(lane-120)/4,12+lane%4,24};
    U j=i%32;
    return {1024+((i/32)%2 ? 31-j : j),4*(i/32)+lane-128,0};
}
struct Record {
    U oldrow=~0u,oldcol=~0u,oldpair=~0u,retired=0;
};
struct Count {
    L tiles=0, starts=0, sent=0, retained=0, phases=0, terms=0, multicast=0;
} total;
using Marks=std::array<std::array<unsigned char,16>,rows>;
template<U N,bool Head>
void interval(U begin,U end,Marks &seen) {
    constexpr U M=N==2?1:2;
    constexpr U ranks=M*N;
    constexpr U slices=N==2?1:4;
    static_assert(ranks==2||ranks==8||ranks==16);
    for(U physical=begin;physical<end;++physical) {
        U b=physical-(N==2?120:0);
        U bias[2]={~0u,~0u};
        Record rec[2];
        U current=tile_at<M,N>(b,0).row;
        for(U i=0;i<128;++i){
            const auto ref=reference(physical,i);
            auto tile=tile_at<M,N>(b,i);
            assert(ref.row==tile.row && ref.col==tile.col && current==ref.row);
            assert(tile.bank<2 && !seen.at(ref.row).at(ref.col)++);
            ++total.tiles;
            for(U warp=0;warp<12;++warp)for(U r=0;r<8;++r) {
                U first=current*192+warp*16+r;
                assert(first+8<kRows);
                U base=(ref.row*12+warp)*128+r;
                for(U col=0;col<16;++col){
                    U where=row_record::address(first,col);
                    assert(where==base+(col%4)*8+(col/4)*32);
                    assert(where<row_record::storage/4);
                    ++total.terms;
                }
                ++total.starts;
            }
            current=tile_at<M,N>(b,(i+1)%128).row;
            U panels=0;
            for(U k=0;k<16;++k){
                U s=k%2;
                auto &r=rec[s];
                assert(r.retired==i*8+k/2 && (r.retired%2)==((k/2)&1));
                auto tx=transfer<Head>(tile,i,k);
                U pair=(ref.base+2*((i%2)?(14-(k&~1u))+(k%2):k))%32;
                assert(tx.panel==pair && pair%2==0 && !(panels&(3u<<pair)));
                panels|=3u<<pair;
                U got=0;
                if(tx.bias){assert(k==2);bias[tile.bank]=ref.col;got+=1024;}
                if(tx.x){
                    U mask=0;
                    for(U c=0;c<N;++c){
                        U owner=physical/ranks*ranks+c*M+physical%M;
                        Coord src=reference(owner,i);
                        assert(src.row==ref.row&&src.base==ref.base);
                        for(U a=c;a<2*slices;a+=N){
                            assert(!(mask&(1u<<a)));mask|=1u<<a;
                            U byte=a%slices*(24576/slices);
                            U pos=act_offset_tile(pair,src.row)+(a/slices)*kActStride+byte;
                            assert(pos+24576/slices<=row_record::origin);
                            assert(pos==act_offset(pair+a/slices,ref.row*192)+byte);
                            got+=24576/slices;
                            ++total.multicast;
                        }
                    }
                    assert(mask==((1u<<(2*slices))-1));
                } else {
                    assert(r.oldrow==ref.row&&r.oldpair==pair);
                    assert(!Head||s==0);
                    ++total.retained;
                }
                if(tx.w){
                    for(U j=0;j<2;j++){
                        U owner=physical/M*M+j%M;
                        auto src=reference(owner,i);
                        assert(src.col==ref.col&&src.base==ref.base);
                        U p=((pair+j)*4096+src.col*256)*128;
                        assert(p+32768<=4096*4096);
                        got+=32768;
                    }
                }else{
                    assert(r.oldcol==ref.col&&r.oldpair==pair);
                    ++total.retained;
                }
                assert(tx.bytes==got);
                U credits=0;
                for(U q=0;q<ranks;++q)
                    credits+=U(q%M==physical%M||q/M==(physical%ranks)/M);
                assert(credits==M+N-1);
                total.sent+=credits;
                r={ref.row,ref.col,pair,r.retired+1};
                ++total.phases;
            }
            assert(panels==~0u&&bias[tile.bank]==tile.col);
        }
        assert(current==reference(physical,0).row);
        assert(rec[0].retired==1024&&rec[1].retired==1024);
    }
}
template<bool Head>
void grid(bool main) {
    Marks seen{};
    if(main)interval<8,Head>(0,112,seen);else interval<4,Head>(0,112,seen);
    interval<4,Head>(112,120,seen);
    interval<2,Head>(120,132,seen);
    for(auto &row:seen)for(auto cell:row)assert(cell==1);
}
}
int main() {
    grid<true>(true);grid<true>(false);grid<false>(true);grid<false>(false);
    assert(total.tiles==4*16*rows&&total.starts==96*total.tiles&&total.phases==16*total.tiles);
    std::printf("PASS %llu tiles, %llu row pairs, %llu record addresses, %llu stages, %llu credits, %llu retained pairs, %llu X slices\n",
        total.tiles,total.starts,total.terms,total.phases,total.sent,total.retained,total.multicast);
}

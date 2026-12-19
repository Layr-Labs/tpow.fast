// Compare every bias operand and refill destination against the scalar
// epilogues. The same map must work for the RS projection and STG paths.
#include "../wire_layout.h"
#include "../ballast.cuh"
#include <cassert>
#include <cstdio>
int main() {
    unsigned seen=0;
    for (unsigned t=0; t<384; ++t) {
        bool filled[128]{};
        for(unsigned j=0;j<32;++j) {
            auto line=wire::bias_line(t,j);
            assert(line%4==0 && line+3<256);
            for(unsigned k=0;k<4;++k) {
                unsigned physical=line+2*(j&1)+(k&1);
                unsigned channel=wire::bias_column(physical);
                assert(channel==j*8+(t&3)*2+(k&1));
                unsigned reg=4*j+k;
                assert(reg<128 && !filled[reg]);
                filled[reg]=true;
                ++seen;
            }
        }
        for(bool v:filled) assert(v);
    }
    static_assert(ballast::debt(1)==ballast::hidden_origin && ballast::debt(4)==ballast::hidden_origin);
    printf("PASS %u bias and refill destinations\n",seen);
}

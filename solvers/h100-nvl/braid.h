#pragma once
#include <initializer_list>
namespace braid {
enum Mode : unsigned { Basic, Early, Mixed };
struct Route { Mode inner,last; bool bridge; };
constexpr Route baseline={Basic,Basic,false};
constexpr unsigned rounds=9;
// The first three columns form a Latin square in each group of three
// rounds. Each boundary follows each ordinary mode exactly once and its
// three positions in time sum to 12.
constexpr Mode stage(unsigned r,unsigned j) {return Mode((r%3+r/3+j)%3);}
constexpr unsigned edge(unsigned r) {return (r%3+2*(r/3))%3;}
constexpr Route plan(unsigned r) {
    return {Basic,edge(r)?Early:Basic,edge(r)==2};
}
struct Times { float ms[rounds][4]{}; };
inline double median(double a,double b,double c) {
    if(a>b) {double t=b;b=a;a=t;}
    return b<c?b:(a<c?c:a);
}
inline Route choose(const Times& t,unsigned mismatch) {
    if(mismatch) return baseline;
    double body[3][3]{},edge_ms[3][3]{};
    for(unsigned r=0;r<rounds;++r) {
        for(unsigned j=0;j<4;++j) {
            double v=t.ms[r][j];
            if(!(v>0 && v<1000)) return baseline;
            if(j<3) body[r/3][stage(r,j)]+=v;
            else edge_ms[r/3][edge(r)]=v;
        }
    }
    auto rel=[](double (&a)[3][3],unsigned m,unsigned n) {
        return median(a[0][m]/a[0][n],a[1][m]/a[1][n],a[2][m]/a[2][n]);
    };
    constexpr double margin=0.998;
    Mode inner=Basic;
    double best=margin;
    for(auto m:{Early,Mixed}) {
        double ratio=rel(body,m,Basic);
        if(ratio<best) {best=ratio; inner=m;}
    }
    Mode last=rel(edge_ms,Early,Basic)<margin?Early:Basic;
    return {inner,last,rel(edge_ms,2,last)<0.995};
}
}

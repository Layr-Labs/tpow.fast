// Host-only estimate. No real model, device work or throughput claim.
#include <algorithm>
#include <cassert>
#include <climits>
#include <cstdio>
#include <cstdint>
#include <random>
static constexpr int cost[4]={3237,2960,3156,2268};
static inline int distance(int a,int b) {
    return __builtin_popcount((a^b)&255);
}
// The last edge here wraps the group. This benefits neither candidate.
static int wire(const int* w,int n) {
    int t=0;
    for (int i=0;i<n;++i) {
        int j=(i+8)&(n-1);
        t+=cost[i%4]*distance(w[i],w[(i&~3)|((i+1)&3)])
            +917*distance(w[i],w[(j&~3)|((j+1)&3)])
            +214*distance(w[i],w[j]);
    }
    return t;
}
static void run(int n,int a){
    std::mt19937 rng(3813);
    int w[256],sgn[256],cand[256],x[256];
    int64_t ref=0,best=0,sum=0;
    int changed=0,range=0;
    for(int j=0;j<n;++j) sgn[j]=((j&a)?-1:1);
    for(int t=0;t<65536;++t) {
        int lo=-128,hi=127;
        for(int i=0;i<n;++i){
            w[i]=int(rng()&255)-128;
            x[i]=int(rng()&255)-128;
            int m=(sgn[i]<0 ? -1-w[i] : w[i]);
            lo=std::max(lo,-128-m);
            hi=std::min(hi,127-m);
        }
        int heat=wire(w,n);
        ref+=heat;
        int select=0;
        for(int d=lo;d<=hi;++d){
            for(int i=0;i<n;++i) {
                cand[i]=w[i]+d*sgn[i];
                assert(cand[i]>=-128 && cand[i]<=127);
            }
            int v=wire(cand,n);
            if (v<heat) {select=d;heat=v;}
        }
        for(int i=0;i<n;++i) {
           int q=w[i]+select*sgn[i];
           assert(x[i]*w[i]==x[i]*q-x[i]*select*sgn[i]);
        }
        best+=heat;
        changed+=(select!=0);
        sum+=select*select;
        range+=hi-lo+1;
    }
    std::printf("channels=%3d sign=%2d range=%.2f changed=%.1f%% mean-square=%.2f change=%.4f%% work=%.4f%%\n",n,a,range/65536.,100.*changed/65536.,sum/65536.,100.*(double(best)/ref-1.),100./n);
}
int main() {
    for (int n : {256,128,64,32,16})for (int a:{0,1,2})run(n,a);
}

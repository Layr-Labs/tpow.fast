// Compile as C++17 with the setup_weight_windows and PairLaunch
// definitions inserted as in memory/README.md. There is no CUDA
// dependency in this version. All addresses belong to a real array.
#ifdef NDEBUG
#error "Run with assertions enabled"
#endif
#include <cassert>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <initializer_list>

#define TPOW_FRONT_LINEAR 1
#define TPOW_LINEAR_BACK_MAP 1
#define TPOW_WINDOW_MIB 16

using cudaEvent_t = int;
enum { cudaSuccess=0, cudaLimitPersistingL2CacheSize, cudaLaunchAttributeAccessPolicyWindow,
       cudaLaunchAttributeLaunchCompletionEvent, cudaAccessPropertyPersisting, cudaAccessPropertyNormal };
struct Window {
    void* base_ptr;
    size_t num_bytes;
    float hitRatio;
    int hitProp,missProp;
};
struct cudaLaunchAttribute {
    int id;
    struct {
        struct { cudaEvent_t event; } launchCompletionEvent;
        Window accessPolicyWindow;
    } val;
};
struct cudaLaunchConfig_t { cudaLaunchAttribute* attrs; unsigned numAttrs; };
struct cudaDeviceProp { int persistingL2CacheMaxSize,accessPolicyMaxWindowSize; };
struct Model {
    bool weight_windows;
    int8_t* weight_store;
    struct { int8_t* w; } layers[6];
};
static Model S;
static int scenario,requests,errors;
static int cudaGetDevice(int* d) { *d=3;return scenario==1; }
static int cudaGetLastError() { return ++errors; }
static int cudaGetDeviceProperties(cudaDeviceProp* p,int d) {
    assert(d==3);
    p->persistingL2CacheMaxSize=(16<<20)-(scenario==3);
    p->accessPolicyMaxWindowSize=(32<<20)-(scenario==4);
    return scenario==2;
}
static int cudaDeviceSetLimit(int what,size_t bytes) {
    ++requests;
    assert(what==cudaLimitPersistingL2CacheSize && bytes==(16u<<20));
    return scenario==5;
}

// INSERT_PAIR_LAUNCH

int main() {
    constexpr size_t stride=16u<<20;
    static int8_t storage[4*stride+4096];
    unsigned counts=0,n=0;
    for (unsigned pad : {0u,4096u}) {
        for (scenario=0;scenario<=10;++scenario) {
            requests=errors=0;
            S.weight_store=storage+pad;
            for (int l=1;l<=4;++l)
                S.layers[l].w=S.weight_store+(l-1)*stride+(scenario==l+6);
            if (scenario==6) S.weight_store=nullptr;
            S.weight_windows=setup_weight_windows();
            assert(S.weight_windows==(scenario==0));
            assert(requests==(scenario==0 || scenario==5));
            assert(errors==(scenario==1 || scenario==2 || scenario==5));
            for (unsigned stage=0;stage<2;++stage) for (int e=11;e<=12;++e) {
                PairLaunch setup;
                cudaLaunchConfig_t cfg{};
                setup.set(cfg,e,stage!=0);
                assert(cfg.numAttrs==1u+S.weight_windows);
                assert(cfg.attrs==setup.attrs && cfg.attrs[0].id==cudaLaunchAttributeLaunchCompletionEvent);
                assert(cfg.attrs[0].val.launchCompletionEvent.event==e);
                ++counts;
                if (!S.weight_windows) continue;
                assert(cfg.attrs[1].id==cudaLaunchAttributeAccessPolicyWindow);
                auto w=cfg.attrs[1].val.accessPolicyWindow;
                assert(w.base_ptr==storage+pad+2*stage*stride);
                assert(w.num_bytes==2*stride && w.hitRatio==0.5f);
                assert(w.hitProp==cudaAccessPropertyPersisting && w.missProp==cudaAccessPropertyNormal);
                for (unsigned i=0;i<4;++i)
                    for (unsigned p=0;p<32;++p)
                        for (unsigned col=0;col<16;++col) {
                            auto* start=storage+pad+stride*i+32768u*(16*p+col);
                            auto* base=static_cast<int8_t*>(w.base_ptr);
                            const bool inside=start>=base && start+32768u<=base+w.num_bytes;
                            assert(inside==(i/2==stage));
                            ++n;
                        }
            }
        }
    }
    assert(counts==88 && n==16384);
    std::printf("Weight windows, %u event attributes and %u panels OK\n",counts,n);
}

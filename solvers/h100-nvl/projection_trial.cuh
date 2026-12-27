// Standalone experiment. Compile as C++ for the host check or CUDA for H100.
// See memory/projection_trial.md. This file is never linked into the worker.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>
#ifdef __CUDACC__
#include <cuda_runtime.h>
#define PT_HD __host__ __device__
#else
#define PT_HD
#endif

namespace projection_trial {
using Word = unsigned long long;
constexpr unsigned threads = 384, cols = 4, blocks = 64;
constexpr unsigned pairs = 8, tile = threads * pairs, output = cols * tile;
constexpr unsigned banks = 4, batch = blocks * tile;
constexpr unsigned low = 0x42c000u, high = 0x02c000u, limit = 256*128*128;
static_assert(low >= limit && 16ull*(low + limit) < (1ull << 32));
constexpr unsigned remote_bytes = 3 * 2 * threads * sizeof(Word);
static_assert(remote_bytes == 18432);

// PipeRoute44 is non-linear. Each cluster contains four rows of four columns.
// Four clusters contribute sixteen 256-term partials to each output pair.
PT_HD constexpr unsigned row(unsigned id) { return 0xe44e4ee4u >> (2*(id%16)) & 3; }
PT_HD constexpr unsigned col(unsigned id) { return 0x0f5aa5f0u >> (2*(id%16)) & 3; }
PT_HD constexpr unsigned rank_of(unsigned r, unsigned c) {
    return 0x395f284ed7b1c6a0ull >> (4*(4*r+c)) & 15;
}
PT_HD constexpr unsigned index(unsigned t, unsigned k) {
    return (t / 32) * 256 + k * 32 + t % 32;
}

static void require(bool ok, const char* reason) {
    if (!ok) { std::fprintf(stderr, "%s\n", reason); std::exit(1); }
}

static void host(std::vector<Word>& in, std::vector<Word>& ref) {
    // Generate synthetic register values, including the worst-case lower
    // carry bound and negative upper lanes. Sum signed terms independently.
    std::vector<int64_t> lo(ref.size()), hi(ref.size());
    uint32_t seed = 17;
    auto sample = [&]() {
        seed = 1664525u * seed + 1013904223u;
        return int(seed % (2*limit+1)) - int(limit);
    };
    for (unsigned b=0; b<banks; ++b)
        for (unsigned id=0; id<blocks; ++id)
            for (unsigned i=0; i<tile; ++i) {
                const int a = b==0 ? int(limit) : b==1 ? -int(limit) : sample();
                const int h = b==0 ? -int(limit) : b==1 ? int(limit) : sample();
                const unsigned dst = b*output + row(id)*tile + i;
                lo[dst] += a;
                hi[dst] += h;
                in[b*batch + id*tile+i] = Word(low+a) | (Word(high+h)<<32);
            }
    for (size_t i=0; i<ref.size(); ++i)
        ref[i] = Word(uint32_t(lo[i]+16*low)) | (Word(uint32_t(hi[i]+16*high))<<32);

    // Seed local words, then deliver remote sends in reverse rank order.
    std::vector<Word> slots(blocks * 2 * threads), got(ref.size());
    for (unsigned b=0; b<banks; ++b) {
        unsigned bytes[blocks]{};
        for (unsigned phase=0; phase<2; ++phase)
            for (int id=int(blocks)-1; id>=0; --id) {
                require(rank_of(row(id), col(id)) == id%16u, "invalid route");
                for (unsigned k=0; k<pairs; ++k) {
                    const unsigned dest = (id/16)*16 + rank_of(row(id), k/2);
                    if ((dest!=unsigned(id)) != bool(phase)) continue;
                    for (unsigned t=0; t<threads; ++t) {
                        Word& w = slots[(dest*2 + k%2)*threads+t];
                        const Word v = in[b*batch + id*tile + index(t,k)];
                        if (phase) { w += v; bytes[dest] += sizeof(Word); }
                        else w = v;
                    }
                }
            }
        for (unsigned id=0; id<blocks; ++id) {
            require(bytes[id]==remote_bytes, "bad mbarrier byte count");
            for (unsigned j=0; j<2; ++j)
                for (unsigned t=0; t<threads; ++t)
                    got[b*output + row(id)*tile + index(t,2*col(id)+j)] +=
                        slots[(id*2+j)*threads+t];
        }
    }
    require(got==ref, "host reduction mismatch");
    std::printf("host OK, %zu packed pairs, %u incoming bytes per owner\n",
                ref.size(), remote_bytes);
}

#ifdef __CUDACC__
__device__ __forceinline__ void sync_cluster() {
    asm volatile("barrier.cluster.arrive.aligned; barrier.cluster.wait.aligned;" ::: "memory");
}
__device__ __forceinline__ unsigned map_rank(unsigned local, unsigned rank) {
    unsigned remote;
    asm("mapa.shared::cluster.u32 %0, %1, %2;" : "=r"(remote) : "r"(local), "r"(rank));
    return remote;
}
__device__ __forceinline__ void wait_phase(unsigned bar, unsigned phase) {
    for (;;) {
        unsigned done;
        asm volatile("{ .reg .pred p; "
                     "mbarrier.try_wait.parity.acquire.cluster.shared::cta.b64 p, [%1], %2; "
                     "selp.u32 %0, 1, 0, p; }"
                     : "=r"(done) : "r"(bar), "r"(phase) : "memory");
        if (done) return;
    }
}
__device__ __forceinline__ void global_add(Word* dst, Word v) {
    asm volatile("red.relaxed.gpu.global.add.u64 [%0], %1;" :: "l"(dst), "l"(v) : "memory");
}

constexpr int shared_bytes = 231520;
constexpr unsigned visits = 257;
template<bool Fold>
__global__ void __launch_bounds__(384) reduce(const Word* in, Word* out) {
    extern __shared__ __align__(128) unsigned char buf[];
    // Match the worker's allocation. In the isolated test no TMA writer
    // overlaps this section of the second stage.
    auto* slot = reinterpret_cast<Word*>(buf + 114688);
    const unsigned base = __cvta_generic_to_shared(slot);
    const unsigned bar = base + 2*threads*sizeof(Word);
    const unsigned ready = bar + sizeof(Word);
    const unsigned id=blockIdx.x, t=threadIdx.x, c=col(id), r=row(id);
    if constexpr (Fold) {
        if (!t)
            asm volatile("mbarrier.init.shared::cta.b64 [%0], 1; "
                         "mbarrier.init.shared::cta.b64 [%1], 3; "
                         "fence.mbarrier_init.release.cluster;"
                         :: "r"(bar), "r"(ready) : "memory");
        sync_cluster();
    }
    #pragma unroll 1
    for (unsigned v=0; v<visits; ++v) {
        const Word* src = in + (v%banks)*batch + id*tile;
        Word* dst = out + v*output + r*tile;
        Word x[pairs];
        #pragma unroll
        for (unsigned k=0; k<pairs; ++k) x[k]=src[index(t,k)];
        if constexpr (!Fold) {
            #pragma unroll
            for (unsigned k=0; k<pairs; ++k) global_add(dst+index(t,k), x[k]);
        } else {
            // The local thread is the only reader and initializer of its
            // two slots. Prior wait observed every incoming transaction.
            if (!t)
                asm volatile("mbarrier.arrive.expect_tx.shared::cta.b64 _, [%0], %1;"
                             :: "r"(bar), "r"(remote_bytes) : "memory");
            #pragma unroll
            for (unsigned k=0; k<pairs; ++k)
                if (c==k/2) slot[(k%2)*threads+t] = x[k];
            // Publish only to the three peers in this row. The next ready
            // vote cannot arrive until this CTA has sent data in this phase,
            // which in turn requires this phase's ready wait to have passed.
            __syncthreads();
            if (t<4 && t!=c) {
                const unsigned peer = map_rank(ready,rank_of(r,t));
                asm volatile("mbarrier.arrive.release.cluster.shared::cluster.b64 _, [%0];"
                             :: "r"(peer) : "memory");
            }
            if (!t) wait_phase(ready,v&1);
            __syncthreads();
            #pragma unroll
            for (unsigned owner=0; owner<4; ++owner) {
                if (owner==c) continue;
                const unsigned target = rank_of(r,owner);
                const unsigned remote = map_rank(base+t*sizeof(Word),target);
                const unsigned rb = map_rank(bar,target);
                #pragma unroll
                for (unsigned j=0; j<2; ++j)
                    asm volatile("red.async.relaxed.cluster.shared::cluster."
                                 "mbarrier::complete_tx::bytes.add.u64 [%0], %1, [%2];"
                                 :: "r"(remote+j*threads*unsigned(sizeof(Word))),
                                    "l"(x[2*owner+j]), "r"(rb) : "memory");
            }
            if (!t) wait_phase(bar,v&1);
            __syncthreads();
            #pragma unroll
            for (unsigned j=0; j<2; ++j)
                global_add(dst+index(t,2*c+j),slot[j*threads+t]);
        }
    }
    if constexpr (Fold) sync_cluster();  // Keep remote destinations alive.
}

static void check(cudaError_t e) {
    if (e != cudaSuccess) {
        std::fprintf(stderr, "CUDA %s\n", cudaGetErrorString(e));
        std::exit(1);
    }
}
static void device(const std::vector<Word>& in, const std::vector<Word>& ref) {
    Word *src, *dst;
    std::vector<Word> got(visits*output);
    const size_t bytes = got.size()*sizeof(Word);
    check(cudaMalloc(&src, in.size()*sizeof(Word)));
    check(cudaMalloc(&dst, bytes));
    check(cudaMemcpy(src, in.data(), in.size()*sizeof(Word), cudaMemcpyHostToDevice));
    cudaLaunchAttribute attr{};
    attr.id = cudaLaunchAttributeClusterDimension;
    attr.val.clusterDim = {16,1,1};
    cudaLaunchConfig_t cfg{};
    cfg.gridDim = dim3(blocks);
    cfg.blockDim = dim3(threads);
    cfg.dynamicSmemBytes = shared_bytes;
    cfg.attrs = &attr;
    cfg.numAttrs = 1;
    auto direct = reduce<false>, fold = reduce<true>;
    for (auto f : {direct, fold}) {
        check(cudaFuncSetAttribute(f, cudaFuncAttributeNonPortableClusterSizeAllowed, 1));
        check(cudaFuncSetAttribute(f, cudaFuncAttributeMaxDynamicSharedMemorySize, shared_bytes));
    }
    cudaEvent_t start, stop;
    check(cudaEventCreate(&start));
    check(cudaEventCreate(&stop));
    for (int round=0; round<=8; ++round) {
        for (int turn=0; turn<2; ++turn) {
            const bool folded = (turn ^ round) & 1;
            check(cudaMemset(dst, 0, bytes));
            check(cudaEventRecord(start));
            check(cudaLaunchKernelEx(&cfg, folded ? fold : direct, src, dst));
            check(cudaEventRecord(stop));
            check(cudaEventSynchronize(stop));
            float ms;
            check(cudaEventElapsedTime(&ms, start, stop));
            check(cudaMemcpy(got.data(), dst, bytes, cudaMemcpyDeviceToHost));
            for (size_t i=0; i<got.size(); ++i)
                require(got[i]==ref[i%ref.size()], "device reduction mismatch");
            std::printf("%s %d %s %.3f us/visit OK\n", round?"measured":"warmup",
                        round, folded?"fold":"direct", ms*1000/visits);
        }
    }
    check(cudaEventDestroy(start)); check(cudaEventDestroy(stop));
    check(cudaFree(dst)); check(cudaFree(src));
}
#endif
} // namespace projection_trial

int main() {
    using namespace projection_trial;
    std::vector<Word> input(banks*batch), ref(banks*output);
    host(input,ref);
#ifdef __CUDACC__
    device(input,ref);
#endif
    return 0;
}

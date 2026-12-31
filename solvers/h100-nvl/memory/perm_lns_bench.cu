// Reproducible GPU benchmark for the layer-joint quartet LNS in parc4_perm.cuh.
// Build (from the repository root):
//   nvcc -O3 -std=c++17 -arch=native -I solvers/h100-nvl \
//        solvers/h100-nvl/memory/perm_lns_bench.cu -o /tmp/perm_lns_bench
// Run:
//   /tmp/perm_lns_bench --seeds 3 --outer 2 --rounds 4 --reps 5
// The harness generates fresh random 4096x4096 int8 weights, computes the same
// clipped-Hamming row/column distance matrices with bmma_dist_128x128_and_4096,
// starts from a fresh random bijection per layer, and reports exact full and
// row-only objectives, median/min refinement time, and a bijection check.
#include <cuda_runtime.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include <random>
#include <algorithm>
#include <numeric>

#define TPOW_PAR32_PARC4_ACTIVE 1
#define TPOW_D4_K_WEIGHT 14
#define TPOW_JOINT_K 1
#define TPOW_PARC4 2
#define TPOW_PAR32_MODE 3
#define TPOW_SIDE_TOPO 2
#define TPOW_QB8_WAVES 1
#define TPOW_TAIL_FUSE 3
#define TPOW_WIRE4_PASSES 16
#define TPOW_WIRE4_K32 16
#define TPOW_WIRE4_K16 16
#define TPOW_WIRE4_K8 4
#define TPOW_WIRE4_K4 2
#define TPOW_WIRE4_W4 1
#define TPOW_WIRE4_LNS_K 64
#define TPOW_WIRE4_LNS_ROUNDS 4
#define TPOW_WIRE4_LNS_OUTER 1
#define TPOW_LAP_VCYCLE 0
#include "parc4_perm.cuh"
using namespace tpow_parc4;

#define CK(x) do { cudaError_t e = (x); if (e != cudaSuccess) { fprintf(stderr, "CUDA error %s at %s:%d\n", cudaGetErrorString(e), __FILE__, __LINE__); exit(1); } } while(0)

__global__ void fill_rand_kernel(int8_t* __restrict__ w, size_t nwords, uint64_t seed) {
    size_t i = size_t(blockIdx.x) * blockDim.x + threadIdx.x;
    const size_t stride = size_t(gridDim.x) * blockDim.x;
    for (; i < nwords; i += stride) {
        uint64_t x = (i + 1ull) * 0x9E3779B97F4A7C15ull ^ seed;
        x ^= x >> 30; x *= 0xBF58476D1CE4E5B9ull;
        x ^= x >> 27; x *= 0x94D049BB133111EBull; x ^= x >> 31;
        reinterpret_cast<uint32_t*>(w)[i] = uint32_t(x);
    }
}

__global__ void popc_rows_kernel(const int8_t* __restrict__ w, uint16_t* __restrict__ popc) {
    __shared__ uint32_t s[8];
    const int row = blockIdx.x, layer = blockIdx.y, tid = threadIdx.x;
    const uint32_t* p = reinterpret_cast<const uint32_t*>(w + (size_t(layer) * 4096u + row) * 4096u);
    uint32_t sum = 0;
    for (int i = tid; i < 1024; i += 256) sum += __popc(p[i]);
    sum = __reduce_add_sync(0xffffffffu, sum);
    if ((tid & 31) == 0) s[tid >> 5] = sum;
    __syncthreads();
    if (tid == 0) popc[layer * 4096u + row] = uint16_t(s[0] + s[1] + s[2] + s[3] + s[4] + s[5] + s[6] + s[7]);
}

__global__ void transpose_layers_kernel(const int8_t* __restrict__ src, int8_t* __restrict__ dst, unsigned nlayers) {
    const unsigned layer = blockIdx.z;
    if (layer >= nlayers) return;
    const int r = blockIdx.y * 16 + threadIdx.y;
    const int c = blockIdx.x * 16 + threadIdx.x;
    dst[(size_t(layer) * 4096u + size_t(r)) * 4096u + c] =
        src[(size_t(layer + 1u) * 4096u + size_t(c)) * 4096u + r];
}

template<unsigned W_K32, unsigned W_K16, unsigned W_K8, unsigned W_K4>
__global__ void __launch_bounds__(256)
objective_kernel(const uint8_t* __restrict__ dist, const uint8_t* __restrict__ col_dist,
                 const uint16_t* __restrict__ perm, uint64_t* __restrict__ out) {
    const unsigned tid = threadIdx.x, warp = tid >> 5, lane = tid & 31u, layer = blockIdx.y;
    const unsigned q = blockIdx.x * 8u + warp;
    if (q >= 1024u) return;
    const uint16_t* p = perm + size_t(layer) * 4096u;
    const uint64_t qv = *reinterpret_cast<const uint64_t*>(p + q * 4u);
    const uint8_t* rows = dist + (size_t(layer) << 24);
    const bool has_col = (layer < 3u) && (col_dist != nullptr);
    const uint8_t* cols = has_col ? (col_dist + (size_t(layer) << 24)) : nullptr;
    const uint32_t best = wire_eval_quartet<W_K32, W_K16, W_K8, W_K4>(
        rows, cols, has_col, p, q, qv, lane, layer == 2u);
    if (lane == 0u) atomicAdd(reinterpret_cast<unsigned long long*>(out + layer), (unsigned long long)(best >> 5));
}

template<unsigned K>
static void launch_lns(const uint8_t* dist, const uint8_t* col_dist, uint16_t* perm,
                       uint32_t* cost_cache, uint32_t* memo, uint64_t* src_rows,
                       uint16_t* src_at, uint16_t* pos_of_src, uint16_t* nbr,
                       WireLnsProposal* prop, unsigned layers, unsigned outer, unsigned rounds,
                       cudaStream_t st) {
    for (unsigned o = 0u; o < outer; ++o) {
        for (unsigned color = 0u; color < 4u; ++color) {
            refine_wire_4color_kernel<16,16,4,2><<<dim3(32, layers), 256, 0, st>>>(
                dist, col_dist, perm, color, cost_cache);
            wire_lns_init_kernel<<<dim3(1, layers), 256, 0, st>>>(
                perm, src_rows, src_at, pos_of_src, color);
            wire_lns_cost_kernel<16,16,4,2><<<dim3(8192, layers), 256, 0, st>>>(
                dist, col_dist, perm, src_rows, memo, color);
            wire_lns_select_kernel<K><<<dim3(32, layers), 256, 0, st>>>(memo, nbr, color);
            for (unsigned r = 0u; r < rounds; ++r) {
                wire_lns_propose_kernel<K><<<dim3(32, layers), 256, 0, st>>>(
                    memo, src_at, pos_of_src, nbr, prop, color);
                wire_lns_accept_kernel<<<dim3(1, layers), 256, 0, st>>>(
                    perm, src_rows, src_at, pos_of_src, cost_cache, memo, prop, color);
            }
        }
    }
}

static void launch_local_only(const uint8_t* dist, const uint8_t* col_dist, uint16_t* perm,
                              uint32_t* cost_cache, unsigned layers, cudaStream_t st) {
    for (unsigned color = 0u; color < 4u; ++color)
        refine_wire_4color_kernel<16,16,4,2><<<dim3(32, layers), 256, 0, st>>>(
            dist, col_dist, perm, color, cost_cache);
}

static void launch_paired(const uint8_t* dist, const uint8_t* col_dist, uint16_t* perm,
                          uint32_t* cost_cache, unsigned layers, unsigned passes, cudaStream_t st) {
    constexpr unsigned kMasks[16] = {1u, 2u, 4u, 8u, 16u, 32u, 64u, 128u,
                                     3u, 6u, 12u, 24u, 48u, 96u, 192u, 129u};
    const unsigned kRounds = (passes + 3u) / 4u;
    for (unsigned round = 0u; round < kRounds; ++round) {
        for (unsigned color = 0u; color < 4u; ++color) {
            refine_wire_4color_kernel<16,16,4,2><<<dim3(32, layers), 256, 0, st>>>(
                dist, col_dist, perm, color, cost_cache);
            for (unsigned pair = 0u; pair < 3u && round * 4u + pair + 1u < passes; ++pair) {
                const unsigned step = round * 3u + pair;
                const unsigned mask = kMasks[(step + color * 3u) & 15u];
                refine_wire_pair_kernel<16,16,4,2><<<dim3(32, layers), 256, 0, st>>>(
                    dist, col_dist, perm, cost_cache, color, mask);
            }
        }
    }
}

static double elapsed_ms(cudaEvent_t a, cudaEvent_t b) {
    float ms = 0.f; CK(cudaEventElapsedTime(&ms, a, b)); return double(ms);
}

int main(int argc, char** argv) {
    unsigned seeds = 3u, outer = 2u, rounds = 4u, reps = 7u;
    for (int i = 1; i + 1 < argc; i += 2) {
        if (!strcmp(argv[i], "--seeds")) seeds = unsigned(atoi(argv[i+1]));
        else if (!strcmp(argv[i], "--outer")) outer = unsigned(atoi(argv[i+1]));
        else if (!strcmp(argv[i], "--rounds")) rounds = unsigned(atoi(argv[i+1]));
        else if (!strcmp(argv[i], "--reps")) reps = unsigned(atoi(argv[i+1]));
    }
    const unsigned layers = 4u;
    const size_t N = 4096ull * 4096ull;
    int8_t *d_raw, *d_cols;
    uint16_t *d_row_popc, *d_col_popc, *d_perm, *d_src_at, *d_pos, *d_nbr;
    uint8_t *d_dist, *d_col_dist;
    uint32_t *d_cost, *d_memo;
    uint64_t *d_src_rows, *d_obj;
    WireLnsProposal* d_prop;
    CK(cudaMalloc(&d_raw, 4 * N));
    CK(cudaMalloc(&d_cols, 3 * N));
    CK(cudaMalloc(&d_row_popc, 4 * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&d_col_popc, 3 * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&d_dist, 4 * N));
    CK(cudaMalloc(&d_col_dist, 3 * N));
    CK(cudaMalloc(&d_perm, 4 * 4096 * sizeof(uint16_t)));
    CK(cudaMalloc(&d_cost, 4 * 1024 * sizeof(uint32_t)));
    CK(cudaMalloc(&d_memo, 4ull * 256 * 256 * sizeof(uint32_t)));
    CK(cudaMalloc(&d_src_rows, 4ull * 256 * sizeof(uint64_t)));
    CK(cudaMalloc(&d_src_at, 4ull * 256 * sizeof(uint16_t)));
    CK(cudaMalloc(&d_pos, 4ull * 256 * sizeof(uint16_t)));
    CK(cudaMalloc(&d_nbr, 4ull * 256 * 65 * sizeof(uint16_t)));
    CK(cudaMalloc(&d_prop, 4ull * 256 * sizeof(WireLnsProposal)));
    CK(cudaMalloc(&d_obj, 4 * sizeof(uint64_t)));
    CK(cudaFuncSetAttribute(bmma_dist_128x128_and_4096, cudaFuncAttributeMaxDynamicSharedMemorySize, kBmma128AndSmem));
    cudaEvent_t ev_a, ev_b; CK(cudaEventCreate(&ev_a)); CK(cudaEventCreate(&ev_b));
    cudaDeviceProp dev{};
    CK(cudaGetDeviceProperties(&dev, 0));
    printf("# device %s sm_%d%d SMs=%d\n", dev.name, dev.major, dev.minor, dev.multiProcessorCount);

    std::vector<uint16_t> init_perm(4 * 4096), host_perm(4 * 4096);
    std::vector<uint64_t> host_obj(4);
    auto objective = [&](uint64_t& full, uint64_t& row_only) {
        uint64_t zero[4] = {0,0,0,0};
        CK(cudaMemcpy(d_obj, zero, sizeof(zero), cudaMemcpyHostToDevice));
        objective_kernel<16,16,4,2><<<dim3(128, 4), 256>>>(d_dist, d_col_dist, d_perm, d_obj);
        CK(cudaMemcpy(host_obj.data(), d_obj, sizeof(zero), cudaMemcpyDeviceToHost));
        full = 0; for (int l = 0; l < 4; ++l) full += host_obj[l];
        CK(cudaMemcpy(d_obj, zero, sizeof(zero), cudaMemcpyHostToDevice));
        objective_kernel<0,0,0,0><<<dim3(128, 4), 256>>>(d_dist, d_col_dist, d_perm, d_obj);
        CK(cudaMemcpy(host_obj.data(), d_obj, sizeof(zero), cudaMemcpyDeviceToHost));
        row_only = 0; for (int l = 0; l < 4; ++l) row_only += host_obj[l];
    };
    auto check_bijection = [&]() {
        CK(cudaMemcpy(host_perm.data(), d_perm, host_perm.size() * sizeof(uint16_t), cudaMemcpyDeviceToHost));
        for (unsigned l = 0; l < 4; ++l) {
            std::vector<uint8_t> seen(4096, 0);
            for (unsigned i = 0; i < 4096; ++i) {
                uint16_t v = host_perm[l * 4096 + i];
                if (v >= 4096 || seen[v]) return false;
                seen[v] = 1;
            }
        }
        return true;
    };
    auto reset_perm = [&]() {
        CK(cudaMemcpy(d_perm, init_perm.data(), init_perm.size() * sizeof(uint16_t), cudaMemcpyHostToDevice));
        CK(cudaMemset(d_cost, 0, 4 * 1024 * sizeof(uint32_t)));
    };
    auto bench = [&](const char* name, auto&& run) {
        reset_perm();
        run();
        CK(cudaDeviceSynchronize());
        std::vector<double> ts;
        for (unsigned r = 0; r < reps; ++r) {
            reset_perm();
            CK(cudaEventRecord(ev_a));
            run();
            CK(cudaEventRecord(ev_b)); CK(cudaEventSynchronize(ev_b));
            ts.push_back(elapsed_ms(ev_a, ev_b));
        }
        std::sort(ts.begin(), ts.end());
        uint64_t full = 0, row = 0;
        objective(full, row);
        const bool bij = check_bijection();
        printf("%s,%.4f,%.4f,%llu,%llu,%d\n", name, ts[reps/2], ts.front(),
               (unsigned long long)full, (unsigned long long)row, int(bij));
        return full;
    };

    printf("config,time_ms_med,time_ms_min,obj_full,obj_row,bij\n");
    double sum_full[5] = {};
    for (unsigned s = 0; s < seeds; ++s) {
        fill_rand_kernel<<<4096, 256>>>(d_raw, (4 * N) / 4, 0x123456789abcdef0ull + 0x9e3779b97f4a7c15ull * s);
        popc_rows_kernel<<<dim3(4096, 4), 256>>>(d_raw, d_row_popc);
        CK(cudaGetLastError());
        bmma_dist_128x128_and_4096<<<dim3(528, 4), 256, kBmma128AndSmem>>>(d_raw, d_dist, d_row_popc);
        CK(cudaGetLastError());
        transpose_layers_kernel<<<dim3(256, 256, 3), dim3(16, 16)>>>(d_raw, d_cols, 3u);
        popc_rows_kernel<<<dim3(4096, 3), 256>>>(d_cols, d_col_popc);
        CK(cudaGetLastError());
        bmma_dist_128x128_and_4096<<<dim3(528, 3), 256, kBmma128AndSmem>>>(d_cols, d_col_dist, d_col_popc);
        CK(cudaGetLastError());
        CK(cudaDeviceSynchronize());

        std::mt19937 rng(20261231u + 7919u * s);
        for (unsigned l = 0; l < 4; ++l) {
            std::iota(init_perm.begin() + l * 4096, init_perm.begin() + (l + 1) * 4096, 0);
            std::shuffle(init_perm.begin() + l * 4096, init_perm.begin() + (l + 1) * 4096, rng);
        }
        printf("# seed %u outer %u rounds %u\n", s, outer, rounds);
        sum_full[0] += bench("local_only", [&]() { launch_local_only(d_dist, d_col_dist, d_perm, d_cost, layers, 0); });
        sum_full[1] += bench("paired16", [&]() { launch_paired(d_dist, d_col_dist, d_perm, d_cost, layers, 16u, 0); });
        sum_full[2] += bench("lns16", [&]() { launch_lns<16>(d_dist, d_col_dist, d_perm, d_cost, d_memo, d_src_rows, d_src_at, d_pos, d_nbr, d_prop, layers, outer, rounds, 0); });
        sum_full[3] += bench("lns32", [&]() { launch_lns<32>(d_dist, d_col_dist, d_perm, d_cost, d_memo, d_src_rows, d_src_at, d_pos, d_nbr, d_prop, layers, outer, rounds, 0); });
        sum_full[4] += bench("lns64", [&]() { launch_lns<64>(d_dist, d_col_dist, d_perm, d_cost, d_memo, d_src_rows, d_src_at, d_pos, d_nbr, d_prop, layers, outer, rounds, 0); });
    }
    const char* names[5] = {"local_only", "paired16", "lns16", "lns32", "lns64"};
    for (int i = 0; i < 5; ++i)
        printf("# mean %s obj_full %.1f\n", names[i], sum_full[i] / double(seeds));
    return 0;
}

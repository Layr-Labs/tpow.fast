// Offline verification. Build on sm_90a:
// nvcc -std=c++17 -O3 -arch=sm_90a -Iworker -I. -I$CUTLASS/include \
//   -I$CUTLASS/tools/util/include --expt-relaxed-constexpr \
//   memory/verify_w5_regroup.cu amx.cpp -lcublasLt -lcublas -lcuda -o /tmp/verify_w5
#include <cuda_runtime.h>
#include <cstdio>
#include <random>
#include "../tpow_solver.cu"
#define REQUIRE(x) do { if (!(x)) { \
    std::fprintf(stderr, "failed line %d: %s\n", __LINE__, cudaGetErrorString(cudaGetLastError())); \
    return 1; } } while (0)
template<class T> T* buf(size_t n) {
    T* p = nullptr;
    if (cudaMallocManaged(&p, n * sizeof(T))) std::abort();
    return p;
}
int main() {
    constexpr int d = 4096;
    auto w = buf<int8_t>(32 * d), packed = buf<int8_t>(d * 32);
    auto p = buf<uint16_t>(d), b = buf<unsigned>(d), out = buf<unsigned>(d);
    std::mt19937 rng(39);
    for (int trial = 0; trial < 6; ++trial) {
        for (int i = 0; i < 32 * d; ++i)
            w[i] = trial == 0 ? -128 : trial == 1 ? 127 : trial == 2 ? -127 :
                   trial == 3 ? 0 : int8_t(rng());
        if (trial == 2) w[32 * d - 1] = -128;
        for (int i = 0; i < d; ++i) { p[i] = (i * 43 + 57) % d; b[i] = rng(); out[i] = b[p[i]]; }
        std::copy_n(b + d, 32, out + d);
        w5_regroup_kernel<<<1, 256>>>(w, p);
        w5_flip_bias_kernel<<<32, 128>>>(w, p, out + d);
        REQUIRE(!cudaDeviceSynchronize());
        for (int i = 0; i < d; ++i) out[i] = b[p[i]];
        w5_complement_b4_kernel<<<16, 256>>>(out);
        pack_w5s_perm_kernel<<<512, 256>>>(w, p, reinterpret_cast<uint8_t*>(packed));
        REQUIRE(!cudaDeviceSynchronize());
        uint32_t mask[16];
        REQUIRE(!cudaMemcpyFromSymbol(mask, g_w5_flip, sizeof(mask)));
        bool seen[d] = {};
        for (int i = 0; i < d; ++i) { REQUIRE(p[i] < d && !seen[p[i]]); seen[p[i]] = true; }
        for (int j = 0; j < 32; ++j) {
            int orig = 0, actual = 0;
            for (int i = 0; i < d; ++i) {
                int c = int(p[i]) * 7341 - 1234567;
                bool neg = (mask[i / 256] >> (i / 32 % 8)) & 1;
                int x = int8_t((unsigned(c) * tpow::Q_MUL + b[p[i]]) >> 24);
                int y = int8_t((unsigned(c) * (neg ? -tpow::Q_MUL : tpow::Q_MUL) + out[i]) >> 24);
                int v = w[j * d + p[i]];
                REQUIRE(!neg || v != -128);
                int lc = i % 32;
                int vk = (lc & 16) | ((lc & 8) >> 2) | ((lc & 6) << 1) | (lc & 1);
                int off = (((i / 32) % 4) * 32 + vk) ^ ((j & 7) << 4);
                int wp = packed[(i / 128) * 4096 + j * 128 + off];
                REQUIRE(wp == (neg ? -v : v));
                orig += x * v;
                actual += y * wp;
            }
            REQUIRE(unsigned(orig) * tpow::Q_MUL + b[d + j] ==
                    unsigned(actual) * tpow::Q_MUL + out[d + j]);
        }
    }
    std::puts("E: six masks, packed W5 bytes, bijection and full corrected head words exact");
}

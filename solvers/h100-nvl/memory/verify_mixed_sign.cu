// Build: nvcc -std=c++17 -O3 -arch=sm_90a -Iworker -I. -I$CUTLASS/include \
//   -I$CUTLASS/tools/util/include --expt-relaxed-constexpr \
//   memory/verify_mixed_sign.cu amx.cpp -lcublasLt -lcublas -lcuda -o /tmp/verify_mixed
// Run on any sm_90a device: /tmp/verify_mixed
#include <cuda_runtime.h>
#include <cstdio>
#include <random>
#include <algorithm>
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
    constexpr int d = 4096, size = d * d;
    auto w = buf<int8_t>(4 * size), packed = buf<int8_t>(4 * size);
    auto p = buf<uint16_t>(5 * d);
    auto b = buf<unsigned>(5 * d), out = buf<unsigned>(5 * d);
    std::mt19937 rng(39);
    for (int i = 0; i < 4 * size; ++i) w[i] = int8_t(rng());
    for (int l = 0; l < 4; ++l)
        for (int j = 0; j < 3; ++j) std::fill_n(w + l * size + j * d, d, int8_t(j == 0 ? -128 : j == 1 ? 127 : 0));
    for (int i = 0; i < 5 * d; ++i) { p[i] = (i * 43 + 57) % d; b[i] = rng(); }
    w0_apply_perm_kernel<<<16, 256>>>(w, b, p, packed, out);
    REQUIRE(!cudaDeviceSynchronize());
    for (int i = 0; i < d; ++i) {
        int sum = 0;
        for (int k = 0; k < 64; ++k) sum += w[64 * p[i] + k];
        REQUIRE(out[i] == b[p[i]] - unsigned(sum * 128) * tpow::Q_MUL + 0x80000000u);
    }
    repack_hidden_core8_kernel<<<dim3(512, 4), 256>>>(w, b, p + d, p, packed, packed + size,
        packed + 2 * size, packed + 3 * size, out, out + d, out + 2 * d, out + 3 * d);
    REQUIRE(!cudaDeviceSynchronize());
    for (int l = 0; l < 4; ++l) for (int j = 0; j < d; ++j) {
        int src = p[(l + 1) * d + j], dot = 0, u = 0;
        for (int k = 0; k < d; ++k) {
            int x = int8_t((k * 27 + j) % 256), v = w[l * size + src * d + k];
            dot += x * v;
            u += (x + 128) * v;
        }
        unsigned expected = ((unsigned(dot) * tpow::Q_MUL + b[l * d + src]) >> 24) ^ (l < 3 ? 128 : 0);
        REQUIRE(((unsigned(u) * tpow::Q_MUL + out[l * d + (j ^ 1)]) >> 24) == expected);
    }
    std::puts("F: 4096 embedding biases and 16384 permuted hidden rows exact");
}

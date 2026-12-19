"""Run the digest kernel's three phases serially and compare with hashlib."""
import hashlib
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "tpow_solver.cu").read_text()
start = source.index("constexpr int kDigestThreads")
kernel = source[start:source.index("\n}", source.index("head_digest_kernel(", start)) + 2]
kernel = kernel.replace("__global__ void __launch_bounds__(kDigestThreads)", "void")
kernel = kernel.replace("extern __shared__ __align__(16) uint32_t sy[][132];",
                        "alignas(16) uint32_t sy[kDigestUnits][132] = {};")
# The barrier separates independent producers from consumers of their words.
threads = "for (unsigned tid = 0; tid < kDigestThreads; ++tid) {"
kernel = kernel.replace("__shared__ uint32_t sb", "uint32_t sb")
kernel = kernel.replace("const int tid = threadIdx.x;", threads)
kernel = kernel.replace("__syncthreads();", "}", 1)
kernel = kernel.replace("#pragma unroll 8", threads)
kernel = kernel.replace("__syncthreads();", "}\n" + threads) + "}"

preamble = r"""
#include <cstdint>
#include <cstdio>
struct alignas(16) uint4 { uint32_t x, y, z, w; };
struct { unsigned x; } blockIdx;
uint32_t __byte_perm(uint32_t x, uint32_t y, unsigned selector) {
    const uint64_t bytes = x | (uint64_t(y) << 32);
    uint32_t result = 0;
    for (unsigned i = 0; i < 4; ++i)
        result |= ((bytes >> (8 * ((selector >> (4 * i)) & 7))) & 255) << (8 * i);
    return result;
}
#define TPOW_AUX_OVERLAP 1
#define __CUDA_ARCH__ 900
#include "tpow_device.cuh"
using tpow::DigestMidstate;
"""
driver = r"""
int main() {
    uint8_t seed[32];
    for (unsigned i = 0; i < 32; ++i) seed[i] = i;
    auto mid = tpow::make_digest_midstate(tpow::seed_words(seed));
    alignas(16) uint32_t part[256 * 512], bias[32];
    alignas(16) uint8_t out[256 * 16];
    for (unsigned i = 0; i < 256 * 512; ++i) part[i] = i * 1234567u + (i >> 7);
    for (unsigned i = 0; i < 32; ++i) bias[i] = 0xfedcba97u * i;
    for (unsigned n = 1; n <= 256; ++n) {
        for (blockIdx.x = 0; blockIdx.x * kDigestUnits < n; ++blockIdx.x)
            head_digest_kernel(mid, (1ull << 59) - 256, n, part, bias, out);
        std::fwrite(out, 16, n, stdout);
    }
}
"""

with tempfile.TemporaryDirectory() as tmp:
    exe = Path(tmp) / "digest"
    subprocess.run(["clang++", "-std=c++17", "-O3", "-x", "c++", "-I", root, "-", "-o", exe],
                   input=preamble + kernel + driver, text=True, check=True)
    actual = subprocess.check_output([exe])

expected = bytearray()
offset = 0
for u in range(256):
    rows = bytearray()
    for r in range(16):
        for c in range(32):
            # Invert the projection's warp, lane and accumulator placement.
            lane = 4 * (r % 8) + (c % 8) // 2
            i = u * 512 + (c // 8) * 128 + lane * 4 + (r // 8) * 2 + c % 2
            rows.append((((i * 1234567 + (i >> 7)) * 0x9E3779B1 + c * 0xFEDCBA97) >> 24) & 255)
    unit = (1 << 59) - 256 + u
    msg = b"tpow/v1D" + bytes(range(32)) + unit.to_bytes(8, "little") + rows
    expected.extend(hashlib.sha256(msg).digest()[:16])
    if actual[offset:offset + len(expected)] != expected:
        raise ValueError(f"digest mismatch with {u+1} units")
    offset += len(expected)
if len(actual) != offset:
    raise ValueError("unexpected digest count")
print("ok 1..256 units, including every tail length and the final legal counter")

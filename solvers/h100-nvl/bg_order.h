#pragma once
#include <stdint.h>

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
#include <immintrin.h>
namespace bg_order {
inline bool supported() {
    return __builtin_cpu_supports("avx512f") && __builtin_cpu_supports("avx512bw");
}

#define BG_ISA __attribute__((target("avx512f,avx512bw")))
BG_ISA inline __m512i read32(const uint8_t* ptr) {
    return _mm512_cvtepu8_epi16(_mm256_loadu_si256((const __m256i*)ptr));
}

// One Run 44 BMMA distance table per call. Smaller byte values are better.
// Each worker owns its entire search state. Chains claim quads in alternating
// order, unlike the GPU implementation's simultaneous proposal and arbitration.
BG_ISA inline bool search(const uint8_t* dist, uint16_t* out, int beam) {
    constexpr int N = 4096;
    alignas(64) uint16_t pot[N], base[N];
    uint32_t used[N / 32] = {0xffffffffu}; // one fixed root for each chain
    // Same soft potential as soft_pot_scan_kernel, excluding the diagonal.
    const __m512i t = _mm512_set1_epi8(115);
    for (int i = 0; i < N; ++i) {
        const auto* row = dist + N * i;
        __m512i sum = _mm512_setzero_si512();
        for (int j = 0; j < N; j += 64) {
            __m512i x = _mm512_subs_epu8(t, _mm512_loadu_si512(row + j));
            sum = _mm512_add_epi64(sum, _mm512_sad_epu8(x, _mm512_setzero_si512()));
        }
        int q = int(_mm512_reduce_add_epi64(sum)) - (row[i] < 115 ? 115 - row[i] : 0) - 500;
        pot[i] = q <= 0 ? 0 : q >= 1020 ? 255 : q / 4;
    }

    struct Path { int cost; uint16_t v[4]; };
    constexpr int weight[] = {0,31,22,29};
    for (int s = 0; s < 32; ++s) for (int k = 0; k < 32; ++k) {
        int c = (s & 1) ? 31 - k : k;
        auto* first = out + 4 * ((c >> 1) * 64 + (c & 1)); // par32_perm_idx
        auto* quad = first + s * 8;
        Path front[8] = {}, next[8];
        int count = 1;
        front[0].v[0] = uint16_t(c);
        for (int p = s ? 0 : 1; p < 4; ++p) {
            // Score previous quad, plus wraparound edges for the last quad.
            const auto* rot = s ? dist + N * quad[-8 + ((p+3)&3)] : nullptr;
            const auto* id = s ? dist + N * quad[-8 + p] : nullptr;
            const auto* wr = s == 31 ? dist + N * first[(p+1)&3] : nullptr;
            const auto* wi = s == 31 ? dist + N * first[p] : nullptr;
            for (int j = 0; j < N; j += 32) {
                __m512i val = _mm512_srli_epi16(_mm512_mullo_epi16(
                    _mm512_load_si512(pot+j), _mm512_set1_epi16(2*(31-s))), 4);
                if (s) {
                    __m512i r = read32(rot+j), h = read32(id+j);
                    if (s == 31) {
                        r = _mm512_add_epi16(r, read32(wr+j));
                        h = _mm512_add_epi16(h, read32(wi+j));
                    }
                    val = _mm512_add_epi16(val, _mm512_mullo_epi16(r, _mm512_set1_epi16(30)));
                    val = _mm512_add_epi16(val, _mm512_mullo_epi16(h, _mm512_set1_epi16(7)));
                }
                _mm512_store_si512(base+j, _mm512_mask_mov_epi16(val, used[j/32], _mm512_set1_epi16(32767)));
            }
            int n = 0, keep = p == 3 ? 1 : beam;
            for (int b = 0; b < count; ++b) {
                const auto& prev = front[b];
                const auto* in = p ? dist + N * prev.v[p-1] : nullptr;
                int limit = n == keep ? next[n-1].cost - prev.cost : 32767;
                if (limit <= 0) break;
                if (limit > 32767) limit = 32767; // exclude used entries
                for (int j = 0; j < N; j += 32) {
                    __m512i v = _mm512_load_si512(base+j);
                    if (p) v = _mm512_add_epi16(v,
                        _mm512_mullo_epi16(read32(in+j), _mm512_set1_epi16(weight[p])));
                    uint32_t mask = _mm512_cmplt_epu16_mask(v, _mm512_set1_epi16(limit));
                    if (!mask) continue;
                    alignas(64) uint16_t costs[32];
                    _mm512_store_si512(costs, v);
                    while (mask) {
                        int l = __builtin_ctz(mask), x = j+l;
                        mask &= mask-1;
                        if (costs[l] >= limit) continue;
                        if ((p>0 && prev.v[0]==x) || (p>1 && prev.v[1]==x) || (p>2 && prev.v[2]==x)) continue;
                        int score = prev.cost + costs[l];
                        if (n == keep && score >= next[n-1].cost) continue;
                        int pos = n < keep ? n++ : keep-1;
                        while (pos && next[pos-1].cost > score) {
                            next[pos] = next[pos-1];
                            --pos;
                        }
                        next[pos] = prev;
                        next[pos].cost = score;
                        next[pos].v[p] = uint16_t(x);
                        if (n == keep && next[n-1].cost - prev.cost < limit)
                            limit = next[n-1].cost - prev.cost;
                    }
                }
            }
            if (!n) return false;
            count = n;
            for (int i = 0; i < n; ++i) front[i] = next[i];
        }
        for (int p = 0; p < 4; ++p) {
            int v = quad[p] = front[0].v[p];
            used[v/32] |= 1u << (v&31);
        }
    }
    for (uint32_t mask : used) if (mask != 0xffffffffu) return false;
    return true;
}
#undef BG_ISA
inline bool layer(const uint8_t* dist, uint16_t* out, int beam = 4) {
    return supported() && dist && out && beam > 0 && beam <= 8 && search(dist, out, beam);
}
}
#else
namespace bg_order {
inline bool supported() { return false; }
inline bool layer(const uint8_t*, uint16_t*, int = 4) { return false; }
}
#endif

#pragma once

// Certify full real rank by finding an odd pivot in every column after
// exact factors of two are removed from the remaining square submatrix.
#include "hidden_weights.h"
#include <algorithm>
#include <cassert>

static bool certify(Bytes a, Bytes::size_type n) {
    unsigned precision = 8;
    for (Bytes::size_type k = 0; k < n; ++k) {
        Bytes::size_type row = k, col = k;
        for (;;) {
            // Search the active columns for a unit modulo 2^precision.
            for (col = k; col < n; ++col) {
                for (row = k; row < n && !(a[row*n + col] & 1); ++row) {}
                if (row < n) break;
            }
            if (col < n) break;
            if (--precision == 0) return false; // Inconclusive, not a singularity proof.
            for (Bytes::size_type i = k; i < n; ++i)
                for (Bytes::size_type j = k; j < n; ++j) a[i*n + j] >>= 1;
        }
        if (row != k)
            for (Bytes::size_type j = k; j < n; ++j) std::swap(a[k*n+j], a[row*n+j]);
        if (col != k)
            for (Bytes::size_type i = k; i < n; ++i) std::swap(a[i*n+k], a[i*n+col]);
        const uint8_t* pivot = &a[k*n];
        unsigned inv = 1;
        while ((inv * pivot[k] & 255) != 1) inv += 2;
        for (Bytes::size_type i = k + 1; i < n; ++i) {
            uint8_t* dst = &a[i*n];
            const uint8_t scale = uint8_t(inv * dst[k]);
            for (Bytes::size_type j = k+1; j < n; ++j)
                dst[j] = uint8_t(dst[j] - scale * pivot[j]);
        }
    }
    return true;
}

static void check_rank_certificate() {
    // Includes column swaps, even pivots, a signed entry and a singular case.
    for (int a=-3; a<=3; ++a) for (int b=-3; b<=3; ++b)
        for (int c=-3; c<=3; ++c) for (int d=-3; d<=3; ++d)
            assert(certify({uint8_t(a),uint8_t(b),uint8_t(c),uint8_t(d)}, 2) == (a*d != b*c));
    // A nonzero integer determinant divisible by 256 may be inconclusive.
    assert(!certify({1, 16, 16, 0}, 2));
    assert(certify({0, 1, 0, 0, 0, 2, 4, 0, 0}, 3));
    assert(!certify({1, 2, 3, 4, 5, 6, 5, 7, 9}, 3));
}

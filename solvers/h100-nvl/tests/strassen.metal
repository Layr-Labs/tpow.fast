// Append to the translated expansion kernels to exercise a second reader.
// Each thread produces both output channels for a pair of activation rows.
struct Parts {
    int low, carry, folded;
};

inline Parts split_byte(int value) {
    int carry = (value + 384) / 256 - 1;
    return {value - 256 * carry, carry, value - 128 * carry};
}

inline int both(Parts a, Parts b) {
    return a.low * b.low + 256 * (a.carry * b.folded + a.folded * b.carry);
}

inline int one(Parts a, int b) {
    return a.low * b + 256 * (a.carry * b);
}

kernel void strassen(device const char* x [[buffer(0)]], device const char* w [[buffer(1)]],
                     device const uint* bias [[buffer(2)]], device char* y [[buffer(3)]],
                     constant uint3& shape [[buffer(4)]], device atomic_uint* mismatch [[buffer(5)]],
                     uint index [[thread_position_in_grid]]) {
    uint n = shape.x, h = n / 2, row = 2 * (index / h), j = index % h;
    uint wi = j * n, xi = row * n;
    int m1 = 0, m2 = 0, m3 = 0, m4 = 0, m5 = 0, m6 = 0, m7 = 0;
    int4 reference = 0;
    for (uint k = 0; k < h; ++k) {
        int a = w[wi+k], b = w[wi+k+h], c = w[wi+h*n+k], d = w[wi+h*n+k+h];
        int e = x[xi+k], f = x[xi+n+k], g = x[xi+k+h], t = x[xi+n+k+h];
        reference += int4(a*e+b*g, a*f+b*t, c*e+d*g, c*f+d*t);
        m1 += both(split_byte(a+d), split_byte(e+t));
        m2 += one(split_byte(c+d), e);
        m3 += one(split_byte(f-t), a);
        m4 += one(split_byte(g-e), d);
        m5 += one(split_byte(a+b), t);
        m6 += both(split_byte(c-a), split_byte(e+f));
        m7 += both(split_byte(b-d), split_byte(g+t));
    }
    int4 sums(m1+m4-m5+m7, m3+m5, m2+m4, m1-m2+m3+m6);
    if (any(sums != reference))
        atomic_fetch_min_explicit(mismatch, index, memory_order_relaxed);
    uint4 b(bias[j], bias[j], bias[j+h], bias[j+h]);
    char4 q = as_type<char4>(uchar4(((uint4(sums) + shape.z) * Q_MUL + b) >> 24));
    y[xi+j] = q.x;
    y[xi+n+j] = q.y;
    y[xi+j+h] = q.z;
    y[xi+n+j+h] = q.w;
}

# Candidate rf129 for an isolated H100 NVL test

This patch starts at the x101s working sources for e981753c. It is
an experiment. See [measurements and limitations](rowrouting.md).
Use a separate copy of the working tree for a GPU trial. A clean
checkout of the upstream commit has a different baseline.

From the root of that copy, Git can read this document directly.

```bash
candidate=solvers/h100-nvl/memory/rowroutingpatch.md
git apply --check --whitespace=error "$candidate"
git apply --whitespace=error "$candidate"
```

This changes five source files including a new header. A later
`git apply -R "$candidate"` in the same copy restores the original
source if those files still match. No build products belong in the
solver directory.

```diff
diff --git a/solvers/h100-nvl/channel_cover.cuh b/solvers/h100-nvl/channel_cover.cuh
new file mode 100644
--- /dev/null
+++ b/solvers/h100-nvl/channel_cover.cuh
@@ -0,0 +1,93 @@
+#pragma once
+#include <stdint.h>
+
+// Full-width linear walk with additional quartet, stride-eight and lag-two
+// costs. See 12a29707 and c283b9f8 for the 4096-row search, and 26e7714f /
+// 8b4068ac for the two interleaved quartet arrays. The preceding row
+// remains a neighbor across the physical boundary between two quartets.
+namespace linear_cover {
+#ifdef __CUDACC__
+#define WALK_HD __host__ __device__ __forceinline__
+#else
+#define WALK_HD inline
+#endif
+constexpr unsigned kChannels=4096,kThreads=512,kLocal=kChannels/kThreads;
+constexpr unsigned kBad=0xffffffffu,kMask=kChannels-1;
+static_assert(kLocal==8 && kThreads/32<=32);
+struct Prices {unsigned adjacent,two,side,up,wrap;};
+WALK_HD Prices prices(unsigned t){
+    unsigned r=t&255;
+    // Include the first link across quartets and both internal pair types.
+    unsigned k=r&3;
+    unsigned edge=k==3 ? 12u : k==2 ? 8u : k==1 ? 10u : 5u;
+    return {r==0?0u:edge, r>=2?1u:0u, k==3?8u:0u, r>=8?3u:0u,r>=248?3u:0u};
+}
+// Each of the two unsigned 16-bit lanes accumulates at most 27*255.
+// Their sum cannot carry across the lane boundary.
+static_assert(27u*255<65536 && 27u*255*kChannels+kMask<kBad);
+WALK_HD unsigned split(unsigned v){return v&0x00ff00ffu;}
+WALK_HD unsigned packed(Prices p,unsigned a,unsigned b,unsigned c,unsigned d,unsigned e){
+    return split(a)*p.adjacent+split(b)*p.two+split(c)*p.side+
+           split(d)*p.up+split(e)*p.wrap;
+}
+WALK_HD unsigned key(unsigned price,unsigned label){
+    return (price<<12)|label;
+}
+#undef WALK_HD
+
+#ifdef __CUDACC__
+__device__ __forceinline__ uint2 read8(const uint8_t* d,unsigned u,unsigned tid,unsigned price){
+    return price?reinterpret_cast<const uint2*>(d+u*kChannels)[tid]:uint2{};
+}
+__global__ void __launch_bounds__(kThreads)
+arrange(const uint8_t* __restrict__ matrix,uint16_t* __restrict__ output){
+    __shared__ unsigned votes[2][kThreads/32];
+    const unsigned tid=threadIdx.x,lane=tid&31;
+    const auto* d=matrix+blockIdx.x*kChannels*kChannels;
+    auto* out=output+blockIdx.x*kChannels;
+    unsigned live=(1u<<kLocal)-1;
+    unsigned one=0,two=0,three=0,recent=0,first=0;
+    #pragma unroll 1
+    for(unsigned t=0;t<kChannels;++t){
+        auto p=prices(t);
+        const auto up=__shfl_sync(0xffffffffu,recent,t&7);
+        const auto wrap=__shfl_sync(0xffffffffu,first,t&7);
+        const auto a=read8(d,one,tid,p.adjacent);
+        const auto b=read8(d,two,tid,p.two);
+        const auto c=read8(d,three,tid,p.side);
+        const auto v=read8(d,up,tid,p.up);
+        const auto w=read8(d,wrap,tid,p.wrap);
+        unsigned best=kBad;
+        #pragma unroll
+        for(unsigned j=0;j<4;++j){
+            unsigned shift=(j&1)*8;
+            unsigned u=packed(p,(j<2?a.x:a.y)>>shift,(j<2?b.x:b.y)>>shift,
+                              (j<2?c.x:c.y)>>shift,(j<2?v.x:v.y)>>shift,
+                              (j<2?w.x:w.y)>>shift);
+            unsigned k=(j/2)*4+(j&1);
+            if(live&(1u<<k)) best=min(best,key(u&65535u,tid*kLocal+k));
+            if(live&(4u<<k)) best=min(best,key(u>>16,tid*kLocal+k+2));
+        }
+        unsigned ballot=__reduce_min_sync(0xffffffffu,best);
+        auto* slot=votes[t&1];
+        if(lane==0) slot[tid>>5]=ballot;
+        // The next step writes the other table. This barrier publishes
+        // all 16 votes and retires the previous step's readers.
+        __syncthreads();
+        unsigned pick=lane<kThreads/32 ? slot[lane] : kBad;
+        unsigned label=__reduce_min_sync(0xffffffffu,pick)&kMask;
+        if(tid==label/kLocal){
+            live&=~(1u<<(label%kLocal));
+            out[t]=uint16_t(label);
+        }
+        // Each warp keeps the last eight and first eight labels in lanes
+        // zero through seven, with equal indices eight positions apart.
+        if(lane==(t&7)){
+            recent=label;
+            if((t&255)<8) first=label;
+        }
+        three=two;two=one;one=label;
+    }
+}
+#endif
+} // namespace linear_cover
diff --git a/solvers/h100-nvl/embed_panel_v4.cuh b/solvers/h100-nvl/embed_panel_v4.cuh
--- a/solvers/h100-nvl/embed_panel_v4.cuh
+++ b/solvers/h100-nvl/embed_panel_v4.cuh
@@ -140,6 +140,8 @@

         #pragma unroll
         for (int g = 0; g < 4; ++g) {
+            // All three loaders exchange the two biases within each pair
+            // when populating this cache. Consume the opposite half below.
             uint2 bp[8];
             #pragma unroll
             for (int j = 0; j < 4; ++j) {
@@ -154,8 +156,8 @@
                 #pragma unroll
                 for (int j = 0; j < 8; ++j) {
                     int a = g * 32 + j * 4 + i * 2;
-                    p[j * 2]     = c[a]     * kQMul + bp[j].x;
-                    p[j * 2 + 1] = c[a + 1] * kQMul + bp[j].y;
+                    p[j * 2]     = c[a]     * kQMul + bp[j].y;
+                    p[j * 2 + 1] = c[a + 1] * kQMul + bp[j].x;
                 }
                 uint32_t o0 = pack_top(p[0],  p[1],  p[2],  p[3]);
                 uint32_t o1 = pack_top(p[4],  p[5],  p[6],  p[7]);
@@ -197,7 +199,7 @@
     const int tid = threadIdx.x, wg = tid / 128;
     auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
     for (int j = tid; j < NC * BN; j += 384) {
-        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
+        cached[j ^ 1] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
     }
     if (tid == 0) {
         #pragma unroll
diff --git a/solvers/h100-nvl/first_product.cuh b/solvers/h100-nvl/first_product.cuh
--- a/solvers/h100-nvl/first_product.cuh
+++ b/solvers/h100-nvl/first_product.cuh
@@ -97,7 +97,7 @@
     const int tid = threadIdx.x, wg = tid / 128;
     auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
     for (int j = tid; j < NC * BN; j += 384) {
-        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
+        cached[j ^ 1] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
     }
     if (tid == 0) {
         #pragma unroll
diff --git a/solvers/h100-nvl/opening_pair.cuh b/solvers/h100-nvl/opening_pair.cuh
--- a/solvers/h100-nvl/opening_pair.cuh
+++ b/solvers/h100-nvl/opening_pair.cuh
@@ -95,7 +95,11 @@
     FHD constexpr Tile locate(unsigned i) const {
         if (!consumer()) {
             const unsigned col = 4 * group + c;
-            const unsigned visit = ((col - phase / 2) & 15) ^ (((i + 1) & 1) ? 14 : 0);
+            // plan() gives both producer indices in [0,4), so col is
+            // already in [0,16). Subtracting eight modulo 16 flips bit
+            // three. The additional even-step XOR is 8 xor 14 = 6.
+            static_assert(phase == 16);
+            const unsigned visit = col ^ ((i & 1u) ? 8u : 6u);
             const unsigned dst = !Src && r < 2 && i < 255 ? (16 * i + visit) % cols : col;
             const unsigned row = Src ? 2 * ((2 * i + r / 2) % ex_slots) + r % 2 : physical(i, r);
             return {row, dst, 0, 0, i == 0, i != 0, false, false};
@@ -242,7 +246,7 @@
     const int tid = threadIdx.x, wg = tid / 128;
     auto* cached = reinterpret_cast<uint32_t*>(smem + BIAS_OFF);
     for (int j = tid; j < NC * BN; j += 384) {
-        cached[j] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
+        cached[j ^ 1] = b0_adj[(j / BN * CN + col) * BN + ((j & 240) | ((j & 12) >> 1) | ((j & 2) << 2) | (j & 1))];
     }
     if (tid == 0) {
         #pragma unroll
diff --git a/solvers/h100-nvl/tpow_solver.cu b/solvers/h100-nvl/tpow_solver.cu
--- a/solvers/h100-nvl/tpow_solver.cu
+++ b/solvers/h100-nvl/tpow_solver.cu
@@ -137,8 +137,9 @@
             #pragma unroll
             for (int i = 0; i < 2; ++i) {
                 int a = g * 32 + j * 4 + i * 2;
-                v[i][j * 2] = c[a] * tpow::Q_MUL + b.x;
-                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + b.y;
+                // Only the embedding uses the ordinary bias layout.
+                v[i][j * 2] = c[a] * tpow::Q_MUL + (Preload ? b.y : b.x);
+                v[i][j * 2 + 1] = c[a + 1] * tpow::Q_MUL + (Preload ? b.x : b.y);
                 if constexpr (Preload && Reset) {
                     asm volatile("mov.b32 %0, %1;" : "=r"(next[a]) : "n"(kOffset));
                     asm volatile("mov.b32 %0, %1;" : "=r"(next[a + 1]) : "n"(kOffset));
@@ -260,8 +261,8 @@
             uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
             #pragma unroll
             for (int i = 0; i < 2; ++i) {
-                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
-                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
+                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.y;
+                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
             }
         }
         uint32_t a0 = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
@@ -320,8 +321,8 @@
             uint2 b = *reinterpret_cast<const uint2*>(bias + kc * 32 + jj * 8 + t * 2);
             #pragma unroll
             for (int i = 0; i < 2; ++i) {
-                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.x;
-                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.y;
+                v[i][jj * 2] = c[kc * 16 + jj * 4 + i * 2] * tpow::Q_MUL + b.y;
+                v[i][jj * 2 + 1] = c[kc * 16 + jj * 4 + i * 2 + 1] * tpow::Q_MUL + b.x;
             }
         }
         a[kc][0] = pack_top(v[0][0], v[0][1], v[0][2], v[0][3]);
@@ -813,11 +814,11 @@
     w5p[idx] = make_uint2(b0, b1);
 }

-// Preserve the 16-group channel order and repacking convention of
-// 0x471 (754938a1) and dadon (dadd2447). A common K permutation does
-// not change a Hamming distance, so all four layers can use raw rows.
+// A common permutation of reduction coordinates preserves row distances.
+// One complete, symmetric 4096-row plane per hidden layer. The byte
+// distances follow 0x471 (754938a1) and dadon (dadd2447).
 // Count each row once. The result is at most 32768, so it fits in
-// the permutation scratch before chain1024_u8 overwrites that storage.
+// the permutation scratch before the paired selection overwrites that storage.
 // As in 3125f8d0, |A xor B| = |A| + |B| - 2*|A and B|. This avoids
 // sm_90a's out-of-line implementation of the XOR binary matrix product.
 __global__ void row_popcounts(const int8_t* __restrict__ raw, uint16_t* __restrict__ ones) {
@@ -835,15 +836,15 @@
 }

 __global__ void __launch_bounds__(128)
-bmma_dist1024_u8(const int8_t* __restrict__ packed, const uint16_t* __restrict__ ones,
+bmma_dist4096_u8(const int8_t* __restrict__ packed, const uint16_t* __restrict__ ones,
                   uint8_t* __restrict__ dist_u8) {
     if (blockIdx.x > blockIdx.y) return;
     __shared__ __align__(16) uint32_t sA[64][36];
     __shared__ __align__(16) uint32_t sB[64][36];
     const int tid = threadIdx.x, warp = tid >> 5, lane = tid & 31;
     const int wy = warp >> 1, wx = warp & 1;
-    const int grp = blockIdx.z; // 4 layers x 4 independent groups
-    const int g0 = grp * 1024;
+    const int grp = blockIdx.z; // four independent layers
+    const int g0 = grp * 4096;
     const int row0 = blockIdx.y * 64, col0 = blockIdx.x * 64;
     int acc[2][4][4] = {};
     const int g = lane >> 2, t = lane & 3;
@@ -891,7 +892,7 @@
         int q = (v - 15744) >> 2;
         return uint8_t(q < 0 ? 0 : (q > 255 ? 255 : q));
     };
-    uint8_t* dst = dist_u8 + size_t(grp) * 1024u * 1024u;
+    uint8_t* dst = dist_u8 + size_t(grp) * 4096u * 4096u;
     #pragma unroll
     for (int mi = 0; mi < 2; ++mi) {
         #pragma unroll
@@ -902,78 +903,15 @@
             const int x = ones[g0+c0], y = ones[g0+c0+1];
             uint8_t v0 = q8(a + x - 2*acc[mi][nj][0]), v1 = q8(a + y - 2*acc[mi][nj][1]);
             uint8_t v2 = q8(b + x - 2*acc[mi][nj][2]), v3 = q8(b + y - 2*acc[mi][nj][3]);
-            if (r0 >= c0) { dst[size_t(r0)*1024+c0] = v0; dst[size_t(c0)*1024+r0] = v0; }
-            if (r0 >= c0+1) { dst[size_t(r0)*1024+c0+1] = v1; dst[size_t(c0+1)*1024+r0] = v1; }
-            if (r0+8 >= c0) { dst[size_t(r0+8)*1024+c0] = v2; dst[size_t(c0)*1024+r0+8] = v2; }
-            if (r0+8 >= c0+1) { dst[size_t(r0+8)*1024+c0+1] = v3; dst[size_t(c0+1)*1024+r0+8] = v3; }
-        }
-    }
-}
-
-// Scores below this cutoff precede every score outside it. The list
-// is an optimization only. An overflow or an exhausted list always
-// triggers a full scan, including ties at the maximum distance.
-constexpr unsigned kListBytes = 1024 * 32 * sizeof(unsigned);
-// Build in parallel before each path walks its private shared table.
-__global__ void shortlist(const uint8_t* __restrict__ dist_u8, unsigned* __restrict__ global_list) {
-    __shared__ unsigned entries[256];
-    const unsigned tid = threadIdx.x, lane = tid % 32;
-    const unsigned row_id = blockIdx.x * 8 + tid / 32, r = row_id % 1024;
-    const auto* row = dist_u8 + row_id * 1024;
-    unsigned* list = entries + (tid / 32) * 32;
-    unsigned n = 0;
-    #pragma unroll
-    for (unsigned j = 0; j < 32; ++j) {
-        unsigned k = j * 32 + lane;
-        unsigned d = row[k];
-        bool take = d < 112 && k != r;
-        unsigned votes = __ballot_sync(0xffffffffu, take);
-        unsigned pos = n + __popc(votes & ((1u << lane) - 1));
-        if (take && pos < 32) list[pos] = (d << 10) | k;
-        n += __popc(votes);
-    }
-    __syncwarp();
-    global_list[row_id*32 + lane] = lane < n && n <= 32 ? list[lane] : 0xffffffffu;
-}
-
-__global__ void __launch_bounds__(256)
-chain1024_u8(const uint8_t* __restrict__ dist_u8, uint16_t* __restrict__ perm,
-             const unsigned* __restrict__ global_list) {
-    extern __shared__ __align__(16) unsigned entries[];
-    const unsigned tid = threadIdx.x, lane = tid % 32, g0 = blockIdx.x * 1024;
-    const uint8_t* group = dist_u8 + size_t(g0) * 1024;
-    for (unsigned i = tid; i < kListBytes / sizeof(uint4); i += blockDim.x)
-        reinterpret_cast<uint4*>(entries)[i] =
-            reinterpret_cast<const uint4*>(global_list + g0*32)[i];
-    __syncthreads();
-    if (tid >= 32) return;
-
-    // Each lane owns 32 consecutive visited bits. The index is the
-    // low ten bits of a packed (distance, index) comparison key.
-    unsigned cur = 0, used = 0;
-    for (unsigned step = 0; step < 1024; ++step) {
-        unsigned score = entries[cur * 32 + lane];
-        if ((cur >> 5) == lane) {
-            used |= 1u << (cur & 31);
-            perm[g0+step] = uint16_t((g0 & 4095) + cur);
-        }
-        unsigned visited = __shfl_sync(0xffffffffu, used, (score >> 5) & 31);
-        if ((visited >> (score & 31)) & 1u) score = 0xffffffffu;
-        unsigned best = __reduce_min_sync(0xffffffffu, score);
-        if (best == 0xffffffffu && step != 1023) {
-            const auto* row = reinterpret_cast<const uint4*>(group + cur * 1024);
-            const uint4 a = row[2*lane], b = row[2*lane+1];
-            const unsigned data[8] = {a.x,a.y,a.z,a.w,b.x,b.y,b.z,b.w};
-            #pragma unroll
-            for (unsigned j = 0; j < 32; ++j) {
-                unsigned d = data[j/4] >> (8*(j%4)) & 255u;
-                if (!(used & (1u << j))) best = min(best, (d << 10) | (32*lane + j));
-            }
-            best = __reduce_min_sync(0xffffffffu, best);
-        }
-        cur = best & 1023u;
-    }
-}
+            if (r0 >= c0) { dst[size_t(r0)*4096+c0] = v0; dst[size_t(c0)*4096+r0] = v0; }
+            if (r0 >= c0+1) { dst[size_t(r0)*4096+c0+1] = v1; dst[size_t(c0+1)*4096+r0] = v1; }
+            if (r0+8 >= c0) { dst[size_t(r0+8)*4096+c0] = v2; dst[size_t(c0)*4096+r0+8] = v2; }
+            if (r0+8 >= c0+1) { dst[size_t(r0+8)*4096+c0+1] = v3; dst[size_t(c0+1)*4096+r0+8] = v3; }
+        }
+    }
+}
+
+#include "channel_cover.cuh"

 // A thread writes one 32-byte PRG block. Each consecutive pair of
 // source bytes maps to the same lane as three more pairs 8 bytes apart.
@@ -998,9 +936,17 @@
     }
 }

-__global__ void canonical_order(uint16_t* perm) {
+// Exchange adjacent bias entries in all four hidden matrices, following
+// 0x471 eb48108b. The direct path also keeps this layout and needs only
+// the identity permutation for the final projection.
+__global__ void canonical_order(uint16_t* perm,const uint32_t* raw,
+                               uint32_t* b1,uint32_t* b2,uint32_t* b3,uint32_t* b4) {
     const unsigned i = blockIdx.x * blockDim.x + threadIdx.x;
     perm[i] = uint16_t(i);
+    b1[i^1]=raw[i];
+    b2[i^1]=raw[i+4096];
+    b3[i^1]=raw[i+8192];
+    b4[i^1]=raw[i+12288];
 }

 // Stage one canonical W row in shared memory, then gather the preceding
@@ -1026,7 +972,7 @@
     const int src_row = P_out[t];
     reinterpret_cast<uint4*>(s_row)[tid] =
         reinterpret_cast<const uint4*>(raw_w + size_t(src_row) * 4096u)[tid];
-    if (tid == 0) dst_b[t] = raw_b[src_row];
+    if (tid == 0) dst_b[t^1] = raw_b[src_row];
     __syncthreads();

     const int panel = tid >> 3;        // 0..31
@@ -1172,7 +1118,7 @@
     LayerDev layers[6];
     int8_t* raw_w = nullptr;      // 4 x 16 MiB scratch for canonical W1..W4
     uint32_t* raw_b = nullptr;    // 4 x 16 KiB scratch for canonical folded b1..b4
-    uint8_t* dist = nullptr;      // 16 x 1024 x 1024 clipped distances
+    uint8_t* dist = nullptr;      // 4 x 4096 x 4096 clipped distances
     uint16_t* perm = nullptr;     // 4 x 8 KiB P1..P4 permutations
     uint32_t* part[kBuffers] = {};   // [kBatchUnits][512] reduced L5 int32 partials
     uint2* w5p = nullptr;       // packed W5 m16n8k32 B fragments (128 KiB)
@@ -1205,7 +1151,7 @@
             direct_hidden<<<2048, 256, 0, st>>>(tpow::make_prg_midstate(sw, tpow::stream_w(idx + 1)), L.w);
             CK(cudaGetLastError());
         }
-        auto* b = order_channels ? S.raw_b + size_t(idx) * 4096u : L.b;
+        auto* b = S.raw_b + size_t(idx) * 4096u;
         if (prg_fill(sw, tpow::stream_b(idx + 1), 0, uint64_t(L.out) * 4, b, st)) return -1;
     }
     if (prg_fill(sw, tpow::stream_w(5), 0, uint64_t(S.layers[5].out) * S.layers[5].in, S.layers[5].w, st)) return -1;
@@ -1213,20 +1159,16 @@

     if (order_channels) {
         row_popcounts<<<2048,256,0,st>>>(S.raw_w,S.perm);
-        bmma_dist1024_u8<<<dim3(16,16,16),128,0,st>>>(S.raw_w,S.perm,S.dist);
-        // Reuse the first 2 MiB of W1 before repacking. All three
-        // kernels use the same stream and repacking writes W1 in full.
-        static_assert(16 * kListBytes <= 4096 * 4096);
-        auto* lists = reinterpret_cast<unsigned*>(S.layers[1].w);
-        shortlist<<<2048,256,0,st>>>(S.dist, lists);
-        chain1024_u8<<<16,256,kListBytes,st>>>(S.dist, S.perm, lists);
+        bmma_dist4096_u8<<<dim3(64,64,4),128,0,st>>>(S.raw_w,S.perm,S.dist);
+        linear_cover::arrange<<<4,linear_cover::kThreads,0,st>>>(S.dist,S.perm);
         repack_hidden_sw128_4_kernel<<<dim3(4096, 4), 256, 0, st>>>(
             S.raw_w, S.raw_b, S.perm,
             S.layers[1].w, S.layers[2].w, S.layers[3].w, S.layers[4].w,
             S.layers[1].b, S.layers[2].b, S.layers[3].b, S.layers[4].b);
     } else {
         // Only the projection consumes a permutation on the direct path.
-        canonical_order<<<16, 256, 0, st>>>(S.perm + 3 * 4096u);
+        canonical_order<<<16, 256, 0, st>>>(S.perm + 3 * 4096u,S.raw_b,
+            S.layers[1].b,S.layers[2].b,S.layers[3].b,S.layers[4].b);
     }
     CK(cudaGetLastError());
     if (record_events) {
@@ -1860,9 +1802,8 @@
     }
     CK(cudaMalloc(&S.raw_w, size_t(4) * 4096 * 4096));
     CK(cudaMalloc(&S.raw_b, size_t(4) * 4096 * sizeof(uint32_t)));
-    CK(cudaMalloc(&S.dist,size_t(16)*1024*1024*sizeof(uint8_t)));
+    CK(cudaMalloc(&S.dist,size_t(4)*4096*4096*sizeof(uint8_t)));
     CK(cudaMalloc(&S.perm,  size_t(4) * 4096 * sizeof(uint16_t)));
-    CK(cudaFuncSetAttribute(chain1024_u8, cudaFuncAttributeMaxDynamicSharedMemorySize, kListBytes));
     CK(cudaFuncSetAttribute(head_digest_kernel, cudaFuncAttributeMaxDynamicSharedMemorySize, kDigestSmem));
     for (int buf = 0; buf < kBuffers; ++buf) {
 #if TPOW_EMBED_V4
```

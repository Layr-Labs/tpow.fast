// TPoW-v1 host launcher. The device kernels are written in Rust and
// compiled with cuda-oxide to the PTX in tpow_ptx.h; the
// CUDA driver compiles that PTX for the GPU when the solver starts. This file
// owns allocations, streams, events, cluster launches, bundle scheduling and
// ordered digest emission.
#ifndef NDEBUG
#define NDEBUG
#endif
#include <cuda.h>
#include <cuda_runtime.h>
#include <cudaTypedefs.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "tpow_solver.h"
#include "tpow_ptx.h"

namespace {

constexpr uint32_t kGridStrips = 1056;
constexpr uint32_t kMainStrips = 1024;  // Tail pairs compute the others in the second layer pair.
constexpr uint32_t kGridRows = kGridStrips * 192;
constexpr uint32_t kGridUnits = kGridRows / 16;
constexpr uint32_t kMaxGrids = 32;
constexpr uint32_t kBatchUnits = kGridUnits * kMaxGrids;
constexpr uint32_t kMaxRows = kGridRows * kMaxGrids;
constexpr size_t kHiddenWeightBytes = size_t(4) * 4096 * 4096;
constexpr size_t kW0Bytes = 4096u * 64u;
constexpr size_t kW5Bytes = 32u * 4096u;
constexpr size_t kBiasWords = size_t(6) * 4096;
constexpr size_t kX0Bytes = size_t(kMaxRows) * 64;
constexpr size_t kActBytes = size_t(kMaxRows) * 4096;
// 32-bit head sums, 512 per unit. The digest kernel requantizes them.
constexpr size_t kUnitSumBytes = 512 * sizeof(uint32_t);
constexpr size_t kSumBytes = size_t(kBatchUnits) * kUnitSumBytes;
constexpr size_t kDigestBytes = size_t(kBatchUnits) * 16;
constexpr size_t kStripBytes = size_t(32) * 24576;
constexpr size_t kRingMainBytes = size_t(2) * 4 * kStripBytes;
constexpr size_t kRingTailBytes = size_t(2) * kStripBytes;
// Counter words before the kernels' SYNC_STATS: rings, admission,
// claims and the quarter slots of the input ring.
constexpr uint32_t kSyncWords = 128;
// The hidden kernel writes a record per CTA after the counters: SM, cycles,
// ring wait, role. A traced launch then samples a timeline per CTA: for each
// warpgroup and two tiles, 16 steps of issued, ready, committed, drained.
constexpr uint32_t kBlocks = 132;
constexpr uint32_t kRecord = 4;
constexpr uint32_t kTimeline = 3 * 2 * 64;
constexpr uint32_t kRecordWords = kRecord * kBlocks;
constexpr uint32_t kStatWords = (kRecord + kTimeline) * kBlocks;
constexpr int kMainClusters = 7;
constexpr int kPairs = 6;
// Placement probe: flush 192 MiB, then chase one 8 MiB cycle.
constexpr size_t kFlushBytes = size_t(192) << 20;
constexpr uint32_t kProbeLines = 65536;
constexpr double kHalfGapCycles = 25.0;
// Placed weights (the kernels' HOME_* layout): 16 pages of 2 MiB per layer pair,
// each holding one output tile of both layers in 32 KiB boxes. The probe
// chases 4096 lines of one hash parity of a page, 16 of each 4 KiB granule.
constexpr size_t kHomePageBytes = size_t(2) << 20;
constexpr uint32_t kHomePages = 16;
constexpr size_t kHomeRegionBytes = kHomePages * kHomePageBytes;
constexpr uint32_t kHomeHashMask = 0x000AB000;
constexpr uint32_t kHomeChainLines = 4096;
constexpr uint32_t kTuneHome = 4096;
// The kernels' TUNE_ZERO: the second pair's producers clear the sums.
constexpr uint32_t kTuneZero = 8192;
constexpr unsigned kHiddenSmem = 230720;
constexpr unsigned kFeedSmem = 163888;
constexpr unsigned kProbeSmem = 131072;
constexpr unsigned kHashThreads = 128;
// tpow_digest_staged keeps 132 words for each of its 128 units, and
// tpow_input_mid shares an eight-word PRG midstate.
constexpr unsigned kStagedDigestSmem = 128 * 132 * 4;
constexpr unsigned kInputMidSmem = 32;
constexpr int kSides = 3;
constexpr int kMarks = 6;

using FnModuleLoadData = CUresult (CUDAAPI *)(CUmodule*, const void*);
using FnLinkCreate = CUresult (CUDAAPI *)(unsigned, CUjit_option*, void**, CUlinkState*);
using FnLinkAddData = CUresult (CUDAAPI *)(CUlinkState, CUjitInputType, void*, size_t,
                                           const char*, unsigned, CUjit_option*, void**);
using FnLinkComplete = CUresult (CUDAAPI *)(CUlinkState, void**, size_t*);
using FnLinkDestroy = CUresult (CUDAAPI *)(CUlinkState);
using FnFuncGetAttribute = CUresult (CUDAAPI *)(int*, CUfunction_attribute, CUfunction);
using FnModuleGetFunction = CUresult (CUDAAPI *)(CUfunction*, CUmodule, const char*);
using FnFuncSetAttribute = CUresult (CUDAAPI *)(CUfunction, CUfunction_attribute, int);
using FnLaunchKernel = CUresult (CUDAAPI *)(CUfunction, unsigned, unsigned, unsigned,
                                             unsigned, unsigned, unsigned,
                                             unsigned, CUstream, void**, void**);
using FnLaunchKernelEx = CUresult (CUDAAPI *)(const CUlaunchConfig*, CUfunction,
                                              void**, void**);
using FnTensorMapEncodeTiled = CUresult (CUDAAPI *)(
    CUtensorMap*, CUtensorMapDataType, cuuint32_t, void*, const cuuint64_t*, const cuuint64_t*,
    const cuuint32_t*, const cuuint32_t*, CUtensorMapInterleave, CUtensorMapSwizzle,
    CUtensorMapL2promotion, CUtensorMapFloatOOBfill);

// The defaults are the configuration that runs 45 and 46 measured. Development
// switches, read once from TPOW_DEV, set others ("place=0,ahead=1,trace=1",
// "fold=1,uni=0,home=0", "ring0=1,in0=1", "dig=0", "ring1=1", "quarter=0",
// "vote=1,uni=0,home=0", "order=0", "home=2", "cubin=1", "wrap=1", "zero=1",
// "zero=2", "copy=1", "only=1").
// None changes a result except "only", which exists for diagnostics.
struct Options {
    int place = 1;   // Give each layer of a pair its own half of the L2.
    int ahead = 0;   // Warpgroup 2 keeps two steps in flight (TUNE_AHEAD).
    // Clusters of 16 use the routed rank map (TUNE_ROUTED). It led the default
    // map in 12 of 13 paired rounds of runs 31 and 33, by about 0.4%.
    int routed = 1;
    int trace = 0;   // Report phase and per-CTA cycles on stderr.
    // Load tpow_hidden_early, which adds the biases to the accumulators during
    // the tile instead of reading them in the epilogue. It drains every step,
    // so it cannot keep two steps ahead.
    int fold = 0;
    // The first pair writes and reads its ring with the normal L2 policy
    // instead of evict-first (TUNE_RING_NORMAL). Run 36 set this, in0 and the
    // same input policy in the second pair together ("hint") and lost 1.92%;
    // run 37 set it alone and lost 0.56%, with 0.93 more DRAM points.
    int ring0 = 0;
    // The same policy for the second pair's ring. It was the default from
    // before run 30 until run 38, where evict-first cut 0.25 DRAM points and
    // gained 0.37% in 7 of 8 paired rounds.
    int ring1 = 0;
    // The feeders write the input ring and the first pair reads it with the
    // normal L2 policy (TUNE_X_NORMAL in the first pair only).
    int in0 = 0;
    // Load tpow_input_mid and tpow_digest_staged in place of tpow_input and
    // tpow_digest: the input starts each block from a shared PRG midstate, and
    // the digest copies the sums in whole lines before it hashes. Run 37 cut
    // the serial phases from 3.70 to 2.23 ms per bundle with it and gained
    // 0.10%.
    int dig = 1;
    // Diagnostics only: 1 runs only the first layer pair of every bundle, 2
    // only the second, so telemetry sees one pair. The digests are then wrong.
    // With 2 the second pair reads the activations warmup leaves.
    int only = 0;
    // Quarter slots per row of the first pair's input ring, 5 to 8, or 0 to
    // hand over whole strips in 8 slots. The feeders then publish each quarter
    // of K on its own and the first layer returns it when its last transfer
    // lands, so 6 slots hold 4.5 MiB instead of 6 (QUARTER_SHIFT).
    int quarter = 6;
    // Load tpow_hidden_vote, which fences each step's stage offset with a
    // full-warp vote instead of reducing both descriptor bases before the
    // wait. Its descriptors are those of tpow_hidden (vote_fence); ptxas 13.4
    // keeps the bases in registers and drops 368 instructions per kernel.
    int vote = 0;
    // Warpgroup 2 issues the second step of a tile only after warpgroup 0 has
    // committed the first (TUNE_ORDER), so step 2 does not wait a product for
    // the return of step 0.
    int order = 1;
    // Load tpow_hidden_uni, the vote entry with both descriptor bases reduced
    // once before the tile loop and releases that test warp-uniform indices
    // (release_warp), so each step adds its stage in uniform registers.
    int uni = 1;
    // Load tpow_hidden_home and tpow_weights_home: the first pair's weights
    // live in 2 MiB pages that each hold one output tile of both layers, the
    // boxes of each layer in the hash parity that the L2 half running that
    // layer homes, and the first pair loads them with tensor copies
    // (TUNE_HOME). Startup measures which parity each page homes where. With
    // 1, a page without a clear answer, or no L2 split, leaves the first pair
    // on plain weights and tpow_hidden_uni; with 2, startup fails instead, so
    // no measurement of placed weights is of plain ones. It needs uni=1 and
    // place=1. Run 46 placed the second pair's weights too and gained 0.13%
    // (standard error 0.13), short of its bar.
    int home = 1;
    // Link the relocatable object that ptxas -c assembled from the same PTX
    // instead of compiling the PTX in the driver. Only a development header
    // carries it.
    int cubin = 0;
    // Load tpow_hidden_wrap, tpow_hidden_home whose hidden products wrap
    // instead of saturating; every sum stays exact (accumulator_range).
    // Without a clear placement, home=1 keeps that entry on plain weights
    // instead of loading tpow_hidden_uni. It needs home=1 or home=2.
    int wrap = 0;
    // Load tpow_hidden_zero, tpow_hidden_home whose second-pair producers
    // clear the head sums of each strip they publish (TUNE_ZERO), and drop
    // the clear between the pairs. Its fallback and needs are wrap's. zero=1
    // runs both pairs on it; zero=2 only the second, whose producers are the
    // only ones that clear, and keeps the first pair on the main entry: run 50
    // traced the first pair's tiles 0.38% slower on the zero entry.
    int zero = 0;
    // Copy each bundle's digests to the host on a stream of their own, so the
    // next bundle's input does not queue behind the copy.
    int copy = 0;
};

// Consecutive units computed by one pass through the layers.
struct Bundle {
    uint64_t first;  // Global index of the first unit.
    uint32_t units;
    uint32_t grids;
    int slot;        // Input and digest buffers, alternating.
};

struct State {
    Options opt;
    // SMs on the L2 half away from the 8-CTA cluster. Empty until probed.
    uint64_t far[3] = {};
    // One SM on each half, from the same probe: the 8-CTA cluster's and a
    // producer's.
    uint32_t near_sm = 0;
    uint32_t far_sm = 0;
    // Placed weights: on once every page has a measured parity. Bit `tile` of
    // home_first is the parity of the first layer's boxes in page `tile`.
    bool home = false;
    uint32_t home_first = 0;
    CUtensorMap home_map{};
    FnTensorMapEncodeTiled encode = nullptr;
    cudaEvent_t done[2] = {};
    // With copy=1: each bundle's digests are ready, and the stream that copies them.
    cudaEvent_t digested[2] = {};
    cudaStream_t copy = nullptr;
    cudaEvent_t mark[kMarks] = {};
    cudaStream_t stream = nullptr;
    cudaStream_t side[kSides] = {};
    cudaEvent_t ev_launch[2][kSides + 1] = {};
    cudaEvent_t ev_done[2][kSides] = {};
    uint8_t* w_hidden = nullptr;
    uint8_t* w0 = nullptr;
    uint8_t* w5 = nullptr;
    uint32_t* bias = nullptr;
    uint8_t* x0[2] = {};
    uint8_t* act = nullptr;
    uint32_t* sums = nullptr;
    uint8_t* d_digest[2] = {};
    uint8_t* h_digest[2] = {};
    uint8_t* ring_main = nullptr;
    uint8_t* ring_tail = nullptr;
    uint8_t* ring_in = nullptr;
    uint32_t* d_sync = nullptr;
    FnModuleLoadData module_load = nullptr;
    FnLinkCreate link_create = nullptr;
    FnLinkAddData link_add = nullptr;
    FnLinkComplete link_complete = nullptr;
    FnLinkDestroy link_destroy = nullptr;
    FnModuleGetFunction get_function = nullptr;
    FnFuncSetAttribute set_attribute = nullptr;
    FnFuncGetAttribute get_attribute = nullptr;
    FnLaunchKernel launch = nullptr;
    FnLaunchKernelEx launch_ex = nullptr;
    CUmodule module = nullptr;
    CUfunction f_input = nullptr;
    CUfunction f_weights_hidden = nullptr;
    CUfunction f_weights_home = nullptr;
    CUfunction f_weights_small = nullptr;
    CUfunction f_feed = nullptr;
    CUfunction f_digest = nullptr;
    CUfunction f_hidden = nullptr;
    // With home=1, the entry the first pair runs on plain weights.
    CUfunction f_plain = nullptr;
    // With zero=2, the entry of the second pair (tpow_hidden_zero).
    CUfunction f_second = nullptr;
    CUfunction f_probe = nullptr;
    // Milliseconds the driver took to compile the PTX, or -1 for the cubin.
    double compile_ms = -1;
};

State S;

int driver_symbol(const char* name, void** fn) {
    cudaDriverEntryPointQueryResult status = cudaDriverEntryPointSymbolNotFound;
    cudaError_t err = cudaGetDriverEntryPointByVersion(name, fn, 12000, cudaEnableDefault, &status);
    if (err != cudaSuccess || !*fn || status != cudaDriverEntryPointSuccess) {
        std::fprintf(stderr, "tpow_solver: missing driver entry %s (%s, %d)\n",
                     name, cudaGetErrorString(err), int(status));
        return -1;
    }
    return 0;
}

// Build the module with the driver's link API. For PTX it compiles the PTX as
// relocatable code and links it; ptxas -c reproduces that compile, so a
// development run links the gate's relocatable object here too and both paths
// end in the same linker. A development run can keep the image it built.
int link_module(CUjitInputType kind, const void* data, size_t size, const char* name) {
    static char error[1 << 14];
    CUjit_option names[] = {CU_JIT_ERROR_LOG_BUFFER, CU_JIT_ERROR_LOG_BUFFER_SIZE_BYTES,
                            CU_JIT_OPTIMIZATION_LEVEL, CU_JIT_TARGET};
    void* values[] = {error, reinterpret_cast<void*>(uintptr_t(sizeof(error))),
                      reinterpret_cast<void*>(uintptr_t(4)),
                      reinterpret_cast<void*>(uintptr_t(CU_TARGET_COMPUTE_90A))};
    const auto start = std::chrono::steady_clock::now();
    CUlinkState link = nullptr;
    void* image = nullptr;
    size_t bytes = 0;
    CUresult r = S.link_create(4, names, values, &link);
    if (r == CUDA_SUCCESS)
        r = S.link_add(link, kind, const_cast<void*>(data), size, name, 0, nullptr, nullptr);
    if (r == CUDA_SUCCESS) r = S.link_complete(link, &image, &bytes);
    if (r == CUDA_SUCCESS) r = S.module_load(&S.module, image);
    S.compile_ms =
        std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
#ifdef TPOW_DEV_CUBIN
    // The image lives until the link state is destroyed.
    const char* keep = std::getenv("TPOW_JIT_CUBIN");
    if (r == CUDA_SUCCESS && keep && *keep) {
        FILE* f = std::fopen(keep, "wb");
        const bool saved = f && std::fwrite(image, 1, bytes, f) == bytes;
        if (f && std::fclose(f) != 0) {
            std::fprintf(stderr, "tpow_solver: closing %s failed\n", keep);
            r = CUDA_ERROR_UNKNOWN;
        } else if (!saved) {
            std::fprintf(stderr, "tpow_solver: writing %s failed\n", keep);
            r = CUDA_ERROR_UNKNOWN;
        }
    }
#endif
    if (link) S.link_destroy(link);
    if (r != CUDA_SUCCESS) {
        std::fprintf(stderr, "tpow_solver: linking %s failed (%d): %.4000s\n", name, int(r), error);
        return -1;
    }
    return 0;
}

// Compile the embedded PTX for this GPU in the driver.
int compile_ptx() {
    return link_module(CU_JIT_INPUT_PTX, tpow_ptx, sizeof(tpow_ptx), "tpow.ptx");
}

#ifdef TPOW_DEV_CUBIN
// Link the relocatable object that ptxas assembled from the same PTX with -c.
int load_cubin() {
    const size_t hex_len = std::strlen(tpow_cubin_hex);
    if (hex_len == 0 || (hex_len & 1u)) {
        std::fprintf(stderr, "tpow_solver: invalid embedded cubin encoding\n");
        return -1;
    }
    auto nibble = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        return -1;
    };
    std::vector<uint8_t> image(hex_len / 2);
    for (size_t i = 0; i < image.size(); ++i) {
        const int hi = nibble(tpow_cubin_hex[2 * i]);
        const int lo = nibble(tpow_cubin_hex[2 * i + 1]);
        if (hi < 0 || lo < 0) {
            std::fprintf(stderr, "tpow_solver: invalid embedded cubin hex\n");
            return -1;
        }
        image[i] = uint8_t((hi << 4) | lo);
    }
    return link_module(CU_JIT_INPUT_CUBIN, image.data(), image.size(), "tpow.cubin");
}
#endif

int load_module() {
    if (driver_symbol("cuModuleLoadData", reinterpret_cast<void**>(&S.module_load)) ||
        driver_symbol("cuLinkCreate", reinterpret_cast<void**>(&S.link_create)) ||
        driver_symbol("cuLinkAddData", reinterpret_cast<void**>(&S.link_add)) ||
        driver_symbol("cuLinkComplete", reinterpret_cast<void**>(&S.link_complete)) ||
        driver_symbol("cuLinkDestroy", reinterpret_cast<void**>(&S.link_destroy)) ||
        driver_symbol("cuModuleGetFunction", reinterpret_cast<void**>(&S.get_function)) ||
        driver_symbol("cuFuncSetAttribute", reinterpret_cast<void**>(&S.set_attribute)) ||
        driver_symbol("cuFuncGetAttribute", reinterpret_cast<void**>(&S.get_attribute)) ||
        driver_symbol("cuLaunchKernel", reinterpret_cast<void**>(&S.launch)) ||
        driver_symbol("cuLaunchKernelEx", reinterpret_cast<void**>(&S.launch_ex)) ||
        (S.opt.home &&
         driver_symbol("cuTensorMapEncodeTiled", reinterpret_cast<void**>(&S.encode))))
        return -1;
#ifdef TPOW_DEV_CUBIN
    if (S.opt.cubin ? load_cubin() : compile_ptx()) return -1;
#else
    if (compile_ptx()) return -1;
#endif
    CUresult r = CUDA_SUCCESS;
    struct Entry { const char* name; CUfunction* out; };
    const Entry entries[] = {
        {S.opt.dig ? "tpow_input_mid" : "tpow_input", &S.f_input},
        {"tpow_weights_hidden", &S.f_weights_hidden},
        {"tpow_weights_small", &S.f_weights_small},
        {"tpow_feed", &S.f_feed},
        {S.opt.dig ? "tpow_digest_staged" : "tpow_digest", &S.f_digest},
        {S.opt.fold   ? "tpow_hidden_early"
         : S.opt.wrap ? "tpow_hidden_wrap"
         : S.opt.zero == 1 ? "tpow_hidden_zero"
         : S.opt.home ? "tpow_hidden_home"
         : S.opt.uni  ? "tpow_hidden_uni"
         : S.opt.vote ? "tpow_hidden_vote"
                      : "tpow_hidden",
         &S.f_hidden},
        {"tpow_probe", &S.f_probe},
        {S.opt.home ? "tpow_weights_home" : "tpow_weights_hidden", &S.f_weights_home},
        // home=1 runs the first pair on plain weights without a clear placement.
        {S.opt.home == 1 ? "tpow_hidden_uni" : nullptr, &S.f_plain},
        {S.opt.zero == 2 ? "tpow_hidden_zero" : nullptr, &S.f_second},
    };
    for (const auto& e : entries) {
        if (!e.name) continue;
        r = S.get_function(&e.out[0], S.module, e.name);
        if (r != CUDA_SUCCESS) {
            std::fprintf(stderr, "tpow_solver: missing kernel %s (%d)\n", e.name, int(r));
            return -1;
        }
    }
    struct Attribute { CUfunction f; CUfunction_attribute name; int value; };
    const CUfunction_attribute smem = CU_FUNC_ATTRIBUTE_MAX_DYNAMIC_SHARED_SIZE_BYTES;
    // An SM drains before it changes the split of L1 and shared memory, so every
    // kernel of a bundle asks for the largest shared part.
    const CUfunction_attribute split = CU_FUNC_ATTRIBUTE_PREFERRED_SHARED_MEMORY_CARVEOUT;
    const Attribute attributes[] = {
        {S.f_hidden, smem, kHiddenSmem}, {S.f_feed, smem, kFeedSmem},
        {S.f_probe, smem, kProbeSmem},   {S.f_hidden, split, 100},
        {S.f_feed, split, 100},          {S.f_input, split, 100},
        {S.f_digest, split, 100},
        {S.f_hidden, CU_FUNC_ATTRIBUTE_NON_PORTABLE_CLUSTER_SIZE_ALLOWED, 1},
        {S.f_plain, smem, kHiddenSmem}, {S.f_plain, split, 100},
        {S.f_plain, CU_FUNC_ATTRIBUTE_NON_PORTABLE_CLUSTER_SIZE_ALLOWED, 1},
        {S.f_second, smem, kHiddenSmem}, {S.f_second, split, 100},
        {S.f_second, CU_FUNC_ATTRIBUTE_NON_PORTABLE_CLUSTER_SIZE_ALLOWED, 1},
    };
    for (const auto& a : attributes) {
        if (!a.f) continue;  // No plain entry without home=1, no second without zero=2.
        r = S.set_attribute(a.f, a.name, a.value);
        if (r != CUDA_SUCCESS) {
            std::fprintf(stderr, "tpow_solver: function attribute %d failed (%d)\n", int(a.name),
                         int(r));
            return -1;
        }
    }
    // Only the staged digest takes more than the default 48 KiB.
    if (S.opt.dig && (r = S.set_attribute(S.f_digest, smem, kStagedDigestSmem)) != CUDA_SUCCESS) {
        std::fprintf(stderr, "tpow_solver: staged digest attribute failed (%d)\n", int(r));
        return -1;
    }
    // Registers and local bytes of every loaded entry, as the driver or ptxas
    // assembled it.
    if (S.opt.trace) {
        std::fprintf(stderr, "tpow-trace {\"module\":{\"image\":\"%s\",\"compile_ms\":%.1f,"
                     "\"entries\":{", S.opt.cubin ? "cubin" : "ptx", S.compile_ms);
        const char* sep = "";
        for (size_t i = 0; i < sizeof(entries) / sizeof(entries[0]); ++i) {
            const Entry& e = entries[i];
            bool seen = !e.name;
            for (size_t j = 0; j < i && !seen; ++j)
                seen = entries[j].name && !std::strcmp(entries[j].name, e.name);
            if (seen) continue;
            int regs = 0, local = 0;
            if (S.get_attribute(&regs, CU_FUNC_ATTRIBUTE_NUM_REGS, *e.out) != CUDA_SUCCESS ||
                S.get_attribute(&local, CU_FUNC_ATTRIBUTE_LOCAL_SIZE_BYTES, *e.out) !=
                    CUDA_SUCCESS)
                return -1;
            std::fprintf(stderr, "%s\"%s\":[%d,%d]", sep, e.name, regs, local);
            sep = ",";
        }
        std::fprintf(stderr, "}}}\n");
    }
    return 0;
}

int launch(CUfunction fn, cudaStream_t stream, unsigned grid, unsigned block, unsigned smem,
           void** args) {
    CUresult r = S.launch(fn, grid, 1, 1, block, 1, 1, smem, reinterpret_cast<CUstream>(stream),
                          args, nullptr);
    if (r != CUDA_SUCCESS) {
        std::fprintf(stderr, "tpow_solver: kernel launch failed (%d)\n", int(r));
        return -1;
    }
    return 0;
}

// Launch part of a layer pair. `started` fires once all of its blocks run.
int launch_part(CUfunction fn, cudaStream_t stream, unsigned grid, unsigned block,
                unsigned cluster, unsigned smem, cudaEvent_t started, void** args) {
    CUlaunchAttribute attrs[2]{};
    attrs[0].id = CU_LAUNCH_ATTRIBUTE_LAUNCH_COMPLETION_EVENT;
    attrs[0].value.launchCompletionEvent.event = reinterpret_cast<CUevent>(started);
    attrs[0].value.launchCompletionEvent.flags = 0;
    attrs[1].id = CU_LAUNCH_ATTRIBUTE_CLUSTER_DIMENSION;
    attrs[1].value.clusterDim.x = cluster;
    attrs[1].value.clusterDim.y = 1;
    attrs[1].value.clusterDim.z = 1;
    CUlaunchConfig cfg{};
    cfg.gridDimX = grid;
    cfg.gridDimY = 1;
    cfg.gridDimZ = 1;
    cfg.blockDimX = block;
    cfg.blockDimY = 1;
    cfg.blockDimZ = 1;
    cfg.sharedMemBytes = smem;
    cfg.hStream = reinterpret_cast<CUstream>(stream);
    cfg.attrs = attrs;
    cfg.numAttrs = cluster > 1 ? 2 : 1;
    CUresult r = S.launch_ex(&cfg, fn, args, nullptr);
    if (r != CUDA_SUCCESS) {
        std::fprintf(stderr, "tpow_solver: pipeline launch failed (%d)\n", int(r));
        return -1;
    }
    return 0;
}

int launch_weights(const uint32_t seed[8]) {
    {
        uint32_t s0 = seed[0], s1 = seed[1], s2 = seed[2], s3 = seed[3];
        uint32_t s4 = seed[4], s5 = seed[5], s6 = seed[6], s7 = seed[7];
        // The placed generator also takes the parities of the first layer.
        void* args[] = {&s0, &s1, &s2, &s3, &s4, &s5, &s6, &s7, &S.w_hidden, &S.home_first};
        CUfunction weights = S.home ? S.f_weights_home : S.f_weights_hidden;
        if (launch(weights, S.stream, 8192, 256, 0, args)) return -1;
    }
    {
        uint32_t s0 = seed[0], s1 = seed[1], s2 = seed[2], s3 = seed[3];
        uint32_t s4 = seed[4], s5 = seed[5], s6 = seed[6], s7 = seed[7];
        void* args[] = {&s0, &s1, &s2, &s3, &s4, &s5, &s6, &s7, &S.w0, &S.w5, &S.bias};
        if (launch(S.f_weights_small, S.stream, 64, 256, 0, args)) return -1;
    }
    return 0;
}

// Run one pair of hidden layers on all SMs. A launch waits until every block
// of the one before has started, which leaves whole GPCs to the clusters. The
// first pair reads the inputs `x0` through `tpow_feed`, whose four blocks take
// the place of two tail pairs. The second pair applies the head as well.
int launch_pipeline(int stage, uint8_t* x0, uint32_t n_grids) {
    const bool feed = stage == 0;
    void* x = S.act;
    void* w_prod = S.w_hidden + stage * (kHiddenWeightBytes / 2);
    void* w_cons = S.w_hidden + stage * (kHiddenWeightBytes / 2) + kHiddenWeightBytes / 4;
    void* bias_prod = S.bias + (1 + 2 * stage) * 4096;
    void* bias_cons = S.bias + (2 + 2 * stage) * 4096;
    void* w5 = feed ? nullptr : S.w5;
    void* sums = S.sums;
    void* ring_main = S.ring_main;
    void* ring_tail = feed ? S.ring_in : S.ring_tail;
    void* sync = S.d_sync;
    uint32_t steps = n_grids * ((feed ? kGridStrips : kMainStrips) / 4);
    uint32_t tail_strips = feed ? 0 : kGridStrips - kMainStrips;
    // TUNE_RING_NORMAL, TUNE_AHEAD, TUNE_ROUTED, TUNE_X_NORMAL, the quarter
    // field at QUARTER_SHIFT, TUNE_ORDER and TUNE_HOME of the kernels.
    // Only the first pair's weights are placed.
    const bool ring_normal = feed ? S.opt.ring0 != 0 : S.opt.ring1 != 0;
    const uint32_t quarters = feed ? uint32_t(S.opt.quarter) << 4 : 0u;
    uint32_t tune = (ring_normal ? 1u : 0u) | (S.opt.ahead ? 2u : 0u) |
                    (S.opt.routed ? 4u : 0u) | (feed && S.opt.in0 ? 8u : 0u) | quarters |
                    (S.opt.order ? 256u : 0u) | (feed && S.home ? kTuneHome : 0u) |
                    (!feed && S.opt.zero ? kTuneZero : 0u);
    uint32_t trace = S.opt.trace;
    if (cudaMemsetAsync(S.d_sync, 0, kSyncWords * sizeof(uint32_t), S.stream) != cudaSuccess)
        return -1;
    struct Part { cudaStream_t stream; unsigned blocks; unsigned cluster; };
    const Part parts[] = {{S.stream, 112, 16}, {S.side[0], 8, 8}, {S.side[1], feed ? 8u : 12u, 2}};
    cudaEvent_t* started = S.ev_launch[stage];
    for (uint32_t mode = 0; mode < 3; ++mode) {
        const Part& part = parts[mode];
        if (mode && cudaStreamWaitEvent(part.stream, started[mode - 1], 0) != cudaSuccess)
            return -1;
        // Without tail roles the pairs draw from one pool, whatever their half.
        uint64_t far[3] = {};
        if (!feed || mode != 2) std::memcpy(far, S.far, sizeof(far));
        // The placed entry takes the map of the first pair's region and its
        // parities as well, which it reads only under TUNE_HOME; the other
        // entries read 18 arguments.
        void* args[] = {&x, &w_prod, &w_cons, &bias_prod, &bias_cons, &ring_main, &ring_tail,
                        &sync, &steps, &tune, &mode, &trace, &w5, &sums,
                        &far[0], &far[1], &far[2], &tail_strips, &S.home_map, &S.home_first};
        const CUfunction f = !feed && S.f_second ? S.f_second : S.f_hidden;
        if (launch_part(f, part.stream, part.blocks, 384, part.cluster, kHiddenSmem,
                        started[mode], args))
            return -1;
    }
    if (feed) {
        void* w0 = S.w0;
        void* bias0 = S.bias;
        void* ring = S.ring_in;
        uint32_t strips = n_grids * kGridStrips;
        uint32_t feed_tune = (S.opt.in0 ? 8u : 0u) | quarters;
        void* args[] = {&x0, &w0, &bias0, &ring, &sync, &strips, &feed_tune};
        if (cudaStreamWaitEvent(S.side[2], started[2], 0) != cudaSuccess ||
            launch_part(S.f_feed, S.side[2], 4, 256, 1, kFeedSmem, started[3], args))
            return -1;
    }
    for (int i = 0; i < (feed ? kSides : kSides - 1); ++i) {
        if (cudaEventRecord(S.ev_done[stage][i], S.side[i]) != cudaSuccess ||
            cudaStreamWaitEvent(S.stream, S.ev_done[stage][i], 0) != cudaSuccess)
            return -1;
    }
    return 0;
}

// Average L2 load latency seen from `sm` after `home` cached the whole cycle.
int probe_latency(uint32_t* chain, uint32_t* out, uint32_t home, uint32_t sm, double* cycles,
                  uint32_t lines = kProbeLines) {
    if (cudaMemsetAsync(S.act + (size_t(16) << 20), 0, kFlushBytes, S.stream) != cudaSuccess)
        return -1;
    for (uint32_t warm = 1; warm < 2; --warm) {
        uint32_t target = warm ? home : sm;
        void* args[] = {&chain, &lines, &target, &warm, &out};
        if (cudaMemsetAsync(out, 0, 16, S.stream) != cudaSuccess ||
            launch(S.f_probe, S.stream, kBlocks, 128, kProbeSmem, args))
            return -1;
    }
    uint32_t host[4] = {};
    if (cudaStreamSynchronize(S.stream) != cudaSuccess ||
        cudaMemcpy(host, out, sizeof(host), cudaMemcpyDeviceToHost) != cudaSuccess)
        return -1;
    if (host[0] != 1 || host[2] == 0) return 1;
    *cycles = double(host[2]) / 2048.0;
    return 0;
}

// GH100 splits its L2 into two halves of 30 MiB and copies remote lines into
// the reader's half. Two layers hold 32 MiB of weights, so mixing them in one
// half evicts weights. Find which SMs share a half with the 8-CTA cluster and
// give the first layer the others. Clusters move between launches, so the kernel
// picks roles from the SM it runs on. A wrong mask costs speed only, because
// roles stay a permutation. Return 1 to leave the halves unassigned.
int discover_roles() {
    if (launch_pipeline(1, nullptr, 0)) return -1;
    uint32_t stats[kRecordWords] = {};
    if (cudaStreamSynchronize(S.stream) != cudaSuccess ||
        cudaMemcpy(stats, S.d_sync + kSyncWords, sizeof(stats), cudaMemcpyDeviceToHost) != cudaSuccess)
        return -1;
    for (uint32_t i = 0; i < kBlocks; ++i)
        for (uint32_t j = 0; j < i; ++j)
            if (stats[kRecord * i] == stats[kRecord * j]) return 1;
    // Full-period congruential cycle over 2^16 lines defeats stride prefetch.
    std::vector<uint32_t> cycle(size_t(kProbeLines) * 32);
    for (uint32_t i = 0; i < kProbeLines; ++i)
        cycle[size_t(i) * 32] = ((25173u * i + 13849u) & (kProbeLines - 1)) * 32;
    auto* chain = reinterpret_cast<uint32_t*>(S.act);
    uint32_t* out = S.d_sync;
    if (cudaMemcpy(chain, cycle.data(), cycle.size() * 4, cudaMemcpyHostToDevice) != cudaSuccess)
        return -1;
    const uint32_t home = stats[kRecord * 112];
    double lat[kMainClusters + kPairs] = {};
    for (int c = 0; c < kMainClusters + kPairs; ++c) {
        const int block = c < kMainClusters ? 16 * c : 120 + 2 * (c - kMainClusters);
        const int r = probe_latency(chain, out, home, stats[kRecord * block], &lat[c]);
        if (r) return r;
    }
    if (S.opt.trace) {
        std::fprintf(stderr, "tpow-trace {\"latency\":[");
        for (int c = 0; c < kMainClusters + kPairs; ++c)
            std::fprintf(stderr, "%s%.1f", c ? "," : "", lat[c]);
        std::fprintf(stderr, "]}\n");
    }
    double sorted[kMainClusters];
    std::memcpy(sorted, lat, sizeof(sorted));
    std::sort(sorted, sorted + kMainClusters);
    if (sorted[3] - sorted[2] < kHalfGapCycles) return 1;
    const double* pair = lat + kMainClusters;
    const int far_pair = int(std::max_element(pair, pair + kPairs) - pair);
    auto keep = [&](uint32_t first, uint32_t count) {
        for (uint32_t b = first; b < first + count; ++b) {
            const uint32_t sm = stats[kRecord * b];
            if (sm < 192) S.far[sm / 64] |= uint64_t(1) << (sm % 64);
        }
    };
    for (int c = kMainClusters - 1; c >= 0; --c) {
        if (lat[c] >= sorted[3]) {
            keep(16 * c, 16);
            S.far_sm = stats[kRecord * 16 * c];
        }
    }
    keep(120 + 2 * far_pair, 2);
    S.near_sm = home;
    return 0;
}

uint32_t home_parity(uint32_t offset) {
    return uint32_t(__builtin_popcount(offset & kHomeHashMask)) & 1u;
}

// GH100 NVL homes each L2 line in one half by the parity of address bits 12,
// 13, 15, 17 and 19 and a phase of its 2 MiB page (after the frontier
// solver's notes, Apache-2.0). For each page of the first pair's region, a
// consumer SM warms one cycle of lines of each parity and a producer SM then
// times it: lines homed with the producers hit their own half. Those boxes
// take the pair's first layer, which the producers run. A wrong parity costs
// speed only. Return 1 when a page shows a gap under kHalfGapCycles.
static_assert(2 * kHomeRegionBytes == kHiddenWeightBytes, "the first pair's half");
int probe_home() {
    if (reinterpret_cast<uintptr_t>(S.w_hidden) % kHomePageBytes) return 1;
    const uint32_t pages = kHomePages;
    std::vector<uint32_t> image(size_t(pages) * kHomePageBytes / 4);
    for (uint32_t page = 0; page < pages; ++page) {
        for (uint32_t parity = 0; parity < 2; ++parity) {
            std::vector<uint32_t> lines;
            for (uint32_t granule = 0; granule < kHomePageBytes >> 12; ++granule) {
                if (home_parity(granule << 12) != parity) continue;
                for (uint32_t line = 0; line < 32; line += 2) lines.push_back(granule * 32 + line);
            }
            if (lines.size() != kHomeChainLines || lines[0] != parity * 32) return 1;
            // Full-period congruential cycle, as in discover_roles. Offsets are
            // words from the first line of the cycle.
            const size_t page_word = size_t(page) * kHomePageBytes / 4;
            for (uint32_t i = 0; i < kHomeChainLines; ++i) {
                const uint32_t next = (25173u * i + 13849u) & (kHomeChainLines - 1);
                image[page_word + size_t(lines[i]) * 32] = (lines[next] - lines[0]) * 32;
            }
        }
    }
    if (cudaMemcpy(S.w_hidden, image.data(), image.size() * 4, cudaMemcpyHostToDevice) !=
        cudaSuccess)
        return -1;
    double lat[kHomePages][2] = {};
    uint32_t phase = 0;
    bool clear = true;
    for (uint32_t page = 0; page < pages; ++page) {
        for (uint32_t parity = 0; parity < 2; ++parity) {
            auto* chain = reinterpret_cast<uint32_t*>(S.w_hidden + page * kHomePageBytes) +
                          parity * 1024;
            const int r = probe_latency(chain, S.d_sync, S.near_sm, S.far_sm, &lat[page][parity],
                                        kHomePageBytes / 128 - parity * 32);
            if (r) return r;
        }
        if (lat[page][1] < lat[page][0]) phase |= 1u << page;
        clear = clear && std::abs(lat[page][1] - lat[page][0]) >= kHalfGapCycles;
    }
    if (S.opt.trace) {
        std::fprintf(stderr, "tpow-trace {\"home\":[");
        for (uint32_t page = 0; page < pages; ++page)
            std::fprintf(stderr, "%s[%.1f,%.1f]", page ? "," : "", lat[page][0], lat[page][1]);
        std::fprintf(stderr, "],\"home_first\":\"%04x\"}\n", phase);
    }
    if (!clear) return 1;
    const cuuint64_t dims[5] = {128, 128, 4, 4, 128};
    const cuuint64_t strides[4] = {128, 16384, 65536, 262144};
    const cuuint32_t box[5] = {128, 32, 2, 2, 2};
    const cuuint32_t elements[5] = {1, 1, 1, 1, 1};
    if (S.encode(&S.home_map, CU_TENSOR_MAP_DATA_TYPE_UINT8, 5, S.w_hidden, dims, strides, box,
                 elements, CU_TENSOR_MAP_INTERLEAVE_NONE, CU_TENSOR_MAP_SWIZZLE_NONE,
                 CU_TENSOR_MAP_L2_PROMOTION_L2_128B,
                 CU_TENSOR_MAP_FLOAT_OOB_FILL_NONE) != CUDA_SUCCESS) {
        std::fprintf(stderr, "tpow_solver: placed weight map failed\n");
        return -1;
    }
    S.home_first = phase;
    S.home = true;
    return 0;
}

// Phase boundaries of a traced bundle.
int mark(int i) {
    return S.opt.trace && cudaEventRecord(S.mark[i], S.stream) != cudaSuccess ? -1 : 0;
}

int save_stats(int stage) {
    return S.opt.trace &&
           cudaMemcpyAsync(S.d_sync + kSyncWords + (1 + stage) * kStatWords,
                           S.d_sync + kSyncWords, kStatWords * 4,
                           cudaMemcpyDeviceToDevice, S.stream) != cudaSuccess ? -1 : 0;
}

// Print phase milliseconds and, per layer pair, [SM, loop cycles, ring wait
// cycles, role] for every CTA. Steps hold the timeline of one CTA per cluster
// shape, relative to its first sample.
int report(uint32_t units) {
    static const char* names[] = {"input", "l12", "clear", "l34", "digest"};
    std::fprintf(stderr,
                 "tpow-trace {\"units\":%u,\"far\":[\"%llx\",\"%llx\",\"%llx\"],\"home\":%d",
                 units, (unsigned long long)S.far[0], (unsigned long long)S.far[1],
                 (unsigned long long)S.far[2], S.home ? int(S.home_first) : -1);
    for (int i = 0; i + 1 < kMarks; ++i) {
        float ms = 0;
        if (cudaEventElapsedTime(&ms, S.mark[i], S.mark[i + 1]) != cudaSuccess) return -1;
        std::fprintf(stderr, ",\"%s_ms\":%.3f", names[i], ms);
    }
    std::vector<uint32_t> stats(2 * kStatWords);
    if (cudaMemcpy(stats.data(), S.d_sync + kSyncWords + kStatWords, stats.size() * 4,
                   cudaMemcpyDeviceToHost) != cudaSuccess)
        return -1;
    std::fprintf(stderr, ",\"ctas\":[");
    for (uint32_t b = 0; b < 2 * kBlocks; ++b) {
        const uint32_t* row = &stats[b / kBlocks * kStatWords + b % kBlocks * kRecord];
        std::fprintf(stderr, "%s[%u,%u,%u,%u]", b ? "," : "", row[0], row[1], row[2], row[3]);
    }
    // Per pair, the first block of a producer and of a consumer cluster of 16,
    // the first of the cluster of 8 and, in the second pair, the consumer of
    // the tail pairs (role 4), else the first pair block.
    uint32_t sampled[2][4];
    for (uint32_t stage = 0; stage < 2; ++stage) {
        const uint32_t* records = &stats[stage * kStatWords];
        auto first = [&](uint32_t from, uint32_t to, auto pick) {
            for (uint32_t b = from; b < to; ++b)
                if (pick(records[b * kRecord + 3])) return b;
            return from;
        };
        sampled[stage][0] = first(0, 112, [](uint32_t role) { return role < 4; });
        sampled[stage][1] = first(0, 112, [](uint32_t role) { return role >= 4; });
        sampled[stage][2] = 112;
        sampled[stage][3] =
            stage ? first(120, kBlocks, [](uint32_t role) { return role == 4; }) : 120;
    }
    std::fprintf(stderr, "],\"sampled\":[[%u,%u,%u,%u],[%u,%u,%u,%u]],\"steps\":[",
                 sampled[0][0], sampled[0][1], sampled[0][2], sampled[0][3], sampled[1][0],
                 sampled[1][1], sampled[1][2], sampled[1][3]);
    for (uint32_t i = 0; i < 8; ++i) {
        const uint32_t* row =
            &stats[i / 4 * kStatWords + kRecordWords + sampled[i / 4][i % 4] * kTimeline];
        std::fprintf(stderr, "%s[", i ? "," : "");
        // Only a diagnostic build of the kernel samples its steps.
        const uint32_t samples = row[0] ? kTimeline : 0;
        for (uint32_t w = 0; w < samples; ++w)
            std::fprintf(stderr, "%s%d", w ? "," : "", int32_t(row[w] - row[0]));
        std::fprintf(stderr, "]");
    }
    std::fprintf(stderr, "]}\n");
    return 0;
}

int read_options() {
    const char* text = std::getenv("TPOW_DEV");
    if (!text || !*text) return 0;
    struct Key { const char* name; int* value; int low; int high; };
    const Key keys[] = {{"place=", &S.opt.place, 0, 1},
                        {"ahead=", &S.opt.ahead, 0, 1},
                        {"routed=", &S.opt.routed, 0, 1},
                        {"trace=", &S.opt.trace, 0, 1},
                        {"fold=", &S.opt.fold, 0, 1},
                        {"ring0=", &S.opt.ring0, 0, 1},
                        {"in0=", &S.opt.in0, 0, 1},
                        {"dig=", &S.opt.dig, 0, 1},
                        {"ring1=", &S.opt.ring1, 0, 1},
                        {"quarter=", &S.opt.quarter, 0, 8},
                        {"vote=", &S.opt.vote, 0, 1},
                        {"uni=", &S.opt.uni, 0, 1},
                        {"order=", &S.opt.order, 0, 1},
                        {"home=", &S.opt.home, 0, 2},
                        {"cubin=", &S.opt.cubin, 0, 1},
                        {"wrap=", &S.opt.wrap, 0, 1},
                        {"zero=", &S.opt.zero, 0, 2},
                        {"copy=", &S.opt.copy, 0, 1},
                        {"only=", &S.opt.only, 0, 2}};
    while (*text) {
        bool known = false;
        for (const Key& key : keys) {
            const size_t n = std::strlen(key.name);
            if (std::strncmp(text, key.name, n)) continue;
            const int value = text[n] - '0';
            if (value < key.low || value > key.high || (text[n + 1] && text[n + 1] != ',')) break;
            *key.value = value;
            text += n + 1 + (text[n + 1] == ',');
            known = true;
            break;
        }
        if (!known) {
            std::fprintf(stderr, "tpow_solver: bad TPOW_DEV near '%s'\n", text);
            return -1;
        }
    }
    if (S.opt.fold && S.opt.ahead) {
        std::fprintf(stderr, "tpow_solver: fold=1 cannot run with ahead=1\n");
        return -1;
    }
    // Each switch loads its own hidden entry.
    if (S.opt.fold && S.opt.vote) {
        std::fprintf(stderr, "tpow_solver: fold=1 cannot run with vote=1\n");
        return -1;
    }
    if ((S.opt.fold || S.opt.vote) && S.opt.uni) {
        std::fprintf(stderr, "tpow_solver: uni=1 cannot run with fold=1 or vote=1\n");
        return -1;
    }
    // tpow_hidden_home is tpow_hidden_uni with placed first-pair weights,
    // whose halves come from the placement probe.
    if (S.opt.home && (!S.opt.uni || !S.opt.place)) {
        std::fprintf(stderr, "tpow_solver: home=%d needs uni=1 and place=1\n", S.opt.home);
        return -1;
    }
    // tpow_hidden_wrap and tpow_hidden_zero are tpow_hidden_home with one
    // change each, so they need its placement and exclude each other.
    if ((S.opt.wrap || S.opt.zero) && !S.opt.home) {
        std::fprintf(stderr, "tpow_solver: wrap=1 and zero=1 need home=1 or home=2\n");
        return -1;
    }
    if (S.opt.wrap && S.opt.zero) {
        std::fprintf(stderr, "tpow_solver: wrap=1 cannot run with zero=1\n");
        return -1;
    }
#ifndef TPOW_DEV_CUBIN
    if (S.opt.cubin) {
        std::fprintf(stderr, "tpow_solver: cubin=1 needs a development header\n");
        return -1;
    }
#endif
    // Fewer slots leave the feeders less than 14 steps (quarter_wait_order).
    if (S.opt.quarter != 0 && S.opt.quarter < 5) {
        std::fprintf(stderr, "tpow_solver: quarter takes 0 or 5 to 8 slots\n");
        return -1;
    }
    return 0;
}

// Expand the units of a bundle into its input buffer.
int launch_input(const uint32_t seed[8], const Bundle& b) {
    uint32_t s[8];
    std::memcpy(s, seed, sizeof(s));
    uint64_t first_row = b.first * 16, valid_rows = uint64_t(b.units) * 16;
    uint32_t padded_rows = b.grids * kGridRows;
    void* args[] = {&s[0], &s[1], &s[2], &s[3], &s[4], &s[5], &s[6], &s[7],
                    &first_row, &valid_rows, &padded_rows, &S.x0[b.slot]};
    return launch(S.f_input, S.stream, padded_rows / kHashThreads, kHashThreads,
                  S.opt.dig ? kInputMidSmem : 0, args);
}

// Hash the head sums of a bundle and copy the digests to the host.
int launch_digest(const uint32_t seed[8], const Bundle& b) {
    uint32_t s[8];
    std::memcpy(s, seed, sizeof(s));
    uint64_t first = b.first;
    uint32_t units = b.units;
    void* bias = S.bias + 5 * 4096;
    void* args[] = {&s[0], &s[1], &s[2], &s[3], &s[4], &s[5], &s[6], &s[7],
                    &first, &units, &S.sums, &bias, &S.d_digest[b.slot]};
    if (launch(S.f_digest, S.stream, (units + kHashThreads - 1) / kHashThreads, kHashThreads,
               S.opt.dig ? kStagedDigestSmem : 0, args))
        return -1;
    // The host reuses a slot only after its done event, so the next bundle of
    // the other slot need not wait for this copy.
    cudaStream_t copy = S.stream;
    if (S.opt.copy) {
        copy = S.copy;
        if (cudaEventRecord(S.digested[b.slot], S.stream) != cudaSuccess ||
            cudaStreamWaitEvent(copy, S.digested[b.slot], 0) != cudaSuccess)
            return -1;
    }
    return cudaMemcpyAsync(S.h_digest[b.slot], S.d_digest[b.slot], size_t(units) * 16,
                           cudaMemcpyDeviceToHost, copy) != cudaSuccess ||
           cudaEventRecord(S.done[b.slot], copy) != cudaSuccess ? -1 : 0;
}

// Queue one bundle. The sums return to zero between its layer pairs, or with
// zero=1 inside the second one. With only=1 or only=2 the other pair and its
// input or clear are skipped.
int launch_bundle(const uint32_t seed[8], const Bundle& b) {
    const size_t sum_bytes = size_t(b.grids) * kGridUnits * kUnitSumBytes;
    const bool first = S.opt.only != 2, second = S.opt.only != 1;
    return mark(0) || (first && launch_input(seed, b)) || mark(1) ||
           (first && (launch_pipeline(0, S.x0[b.slot], b.grids) || save_stats(0))) ||
           mark(2) ||
           (second && !S.opt.zero &&
            cudaMemsetAsync(S.sums, 0, sum_bytes, S.stream) != cudaSuccess) ||
           mark(3) || (second && (launch_pipeline(1, nullptr, b.grids) || save_stats(1))) ||
           mark(4) || launch_digest(seed, b) || mark(5) ? -1 : 0;
}

int warmup(const uint32_t seed[8]) {
    if (launch_weights(seed)) return -1;
    if (launch_bundle(seed, Bundle{0, 1, 1, 0})) return -1;
    // only=2 skips the first pair, so the second reads what this leaves: a
    // whole bundle of real activations, not memory that was never written,
    // whose zeros would draw less power than a request.
    if (S.opt.only == 2 && (launch_input(seed, Bundle{0, kBatchUnits, kMaxGrids, 0}) ||
                            launch_pipeline(0, S.x0[0], kMaxGrids)))
        return -1;
    // The warmup's digest is never emitted, so wait for its copy here.
    cudaError_t err = cudaStreamSynchronize(S.stream);
    if (err == cudaSuccess && S.opt.copy) err = cudaStreamSynchronize(S.copy);
    if (err != cudaSuccess) {
        std::fprintf(stderr, "tpow_solver: warmup sync failed (%s)\n", cudaGetErrorString(err));
        return -1;
    }
    return 0;
}

}  // namespace

extern "C" int tpow_init(const tpow_params_t* params) {
    if (!params || params->d != 4096 || params->hidden_layers != 4 ||
        params->e != 64 || params->h != 32 || params->m != 16)
        return -1;
    if (read_options()) return -1;
    cudaError_t err = cudaSetDeviceFlags(cudaDeviceScheduleBlockingSync);
    if (err != cudaSuccess) return -1;
    err = cudaSetDevice(0);
    if (err != cudaSuccess) return -1;
    err = cudaStreamCreateWithFlags(&S.stream, cudaStreamNonBlocking);
    if (err != cudaSuccess) return -1;
    for (int i = 0; i < 2; ++i) {
        if (cudaEventCreateWithFlags(&S.done[i], cudaEventBlockingSync | cudaEventDisableTiming) !=
            cudaSuccess)
            return -1;
    }
    for (auto& event : S.mark) {
        if (cudaEventCreateWithFlags(&event, cudaEventDefault) != cudaSuccess) return -1;
    }
    for (auto& side : S.side) {
        if (cudaStreamCreateWithFlags(&side, cudaStreamNonBlocking) != cudaSuccess) return -1;
    }
    if (S.opt.copy) {
        if (cudaStreamCreateWithFlags(&S.copy, cudaStreamNonBlocking) != cudaSuccess) return -1;
        for (auto& event : S.digested) {
            if (cudaEventCreateWithFlags(&event, cudaEventDisableTiming) != cudaSuccess) return -1;
        }
    }
    for (int stage = 0; stage < 2; ++stage) {
        for (auto& event : S.ev_launch[stage]) {
            if (cudaEventCreateWithFlags(&event, cudaEventDisableTiming) != cudaSuccess) return -1;
        }
        for (auto& event : S.ev_done[stage]) {
            if (cudaEventCreateWithFlags(&event, cudaEventDisableTiming) != cudaSuccess) return -1;
        }
    }
    auto alloc = [](void** p, size_t bytes) -> bool {
        return cudaMalloc(p, bytes) == cudaSuccess;
    };
    // The placed region starts on a page of 2 MiB, whose phase the probe
    // measures; the plain layout does not care.
    uint8_t* hidden = nullptr;
    if (!alloc(reinterpret_cast<void**>(&hidden), kHiddenWeightBytes + kHomePageBytes)) return -1;
    S.w_hidden = hidden + (kHomePageBytes - reinterpret_cast<uintptr_t>(hidden) % kHomePageBytes) %
                              kHomePageBytes;
    if (
        !alloc(reinterpret_cast<void**>(&S.w0), kW0Bytes) ||
        !alloc(reinterpret_cast<void**>(&S.w5), kW5Bytes) ||
        !alloc(reinterpret_cast<void**>(&S.bias), kBiasWords * 4) ||
        !alloc(reinterpret_cast<void**>(&S.x0[0]), kX0Bytes) ||
        !alloc(reinterpret_cast<void**>(&S.x0[1]), kX0Bytes) ||
        !alloc(reinterpret_cast<void**>(&S.act), kActBytes) ||
        !alloc(reinterpret_cast<void**>(&S.sums), kSumBytes) ||
        !alloc(reinterpret_cast<void**>(&S.d_digest[0]), kDigestBytes) ||
        !alloc(reinterpret_cast<void**>(&S.d_digest[1]), kDigestBytes) ||
        !alloc(reinterpret_cast<void**>(&S.ring_main), kRingMainBytes) ||
        !alloc(reinterpret_cast<void**>(&S.ring_tail), kRingTailBytes) ||
        !alloc(reinterpret_cast<void**>(&S.ring_in), kRingMainBytes) ||
        !alloc(reinterpret_cast<void**>(&S.d_sync),
               (kSyncWords + 3 * kStatWords) * sizeof(uint32_t)))
        return -1;
    for (auto& host : S.h_digest) {
        if (cudaMallocHost(reinterpret_cast<void**>(&host), kDigestBytes) != cudaSuccess)
            return -1;
    }
    // Samples of a timeline that this kernel does not record stay zero.
    if (cudaMemsetAsync(S.d_sync, 0, (kSyncWords + 3 * kStatWords) * sizeof(uint32_t), S.stream) !=
        cudaSuccess)
        return -1;
    if (load_module()) return -1;
    int found = 1;
    if (S.opt.place) {
        found = discover_roles();
        if (found < 0) return -1;
        if (found) std::fprintf(stderr, "tpow_solver: no L2 split found, using launch order\n");
    }
    // Without a clear placement, home=1 leaves the first pair on plain weights
    // and the uniform entry, which runs 40 to 44 measured; home=2 fails here,
    // so no measurement of placed weights is of plain ones. The choice falls
    // before the weights are generated.
    if (S.opt.home) {
        const int placed = found ? 1 : probe_home();
        if (placed < 0) return -1;
        if (placed) {
            const char* why = found ? "no L2 split" : "no clear parity in every page";
            if (S.opt.home == 2) {
                std::fprintf(stderr, "tpow_solver: home=2 found %s\n", why);
                return -1;
            }
            std::fprintf(stderr, "tpow_solver: %s, so the first pair reads plain weights\n", why);
            // The wrap and zero entries run the uniform entry's code without
            // TUNE_HOME. With zero=2 only the second pair runs the zero entry,
            // which never sets TUNE_HOME there.
            if (!S.opt.wrap && S.opt.zero != 1) S.f_hidden = S.f_plain;
        }
    }
    uint32_t seed[8] = {0};
    if (warmup(seed)) return -1;
    return 0;
}

extern "C" int tpow_run(const uint8_t raw_seed[32], uint64_t first_unit, uint64_t n_units,
                        tpow_emit_fn emit, void* emit_ctx) {
    uint32_t seed[8];
    for (int i = 0; i < 8; ++i) {
        seed[i] = (uint32_t(raw_seed[4 * i]) << 24) | (uint32_t(raw_seed[4 * i + 1]) << 16) |
                  (uint32_t(raw_seed[4 * i + 2]) << 8) | uint32_t(raw_seed[4 * i + 3]);
    }
    if (launch_weights(seed)) return -1;
    uint32_t queued[2] = {};
    auto finish = [&](int slot) -> int {
        if (!queued[slot]) return 0;
        const cudaError_t err = cudaEventSynchronize(S.done[slot]);
        if (err != cudaSuccess) {
            std::fprintf(stderr, "tpow_solver: bundle sync failed (%s)\n", cudaGetErrorString(err));
            return -1;
        }
        const uint32_t units = queued[slot];
        queued[slot] = 0;
        return emit(emit_ctx, S.h_digest[slot], units) != 0 ? -1 : 0;
    };
    auto bundle = [&](uint64_t index) {
        const uint64_t done = index * kBatchUnits;
        const uint32_t units = uint32_t(std::min<uint64_t>(n_units - done, kBatchUnits));
        return Bundle{first_unit + done, units, (units + kGridUnits - 1) / kGridUnits,
                      int(index & 1)};
    };
    const uint64_t count = (n_units + kBatchUnits - 1) / kBatchUnits;
    for (uint64_t i = 0; i < count; ++i) {
        const Bundle b = bundle(i);
        if (finish(b.slot) || launch_bundle(seed, b)) return -1;
        queued[b.slot] = b.units;
        // Tracing never overlaps bundles.
        if (S.opt.trace &&
            (cudaStreamSynchronize(S.stream) != cudaSuccess || report(b.units)))
            return -1;
    }
    return finish(int(count & 1)) || finish(int((count & 1) ^ 1)) ? -1 : 0;
}

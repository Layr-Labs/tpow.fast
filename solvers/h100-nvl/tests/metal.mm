// Local validation only. Feed the output of to_metal.py on stdin.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "../dual_model.cuh"
#include <initializer_list>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace {
id<MTLDevice> gpu;
id<MTLCommandQueue> queue;
id<MTLComputePipelineState> expansion, linear, product, strassen;
id<MTLBuffer> weights[6], biases[6];

// Portable reader for the canonical representation. The H100 runner exercises
// the separate swizzle, cluster scheduling and WGMMA code.
constexpr char reader[] = R"MSL(
kernel void layer(device const char* x [[buffer(0)]], device const char* w [[buffer(1)]],
                  device const uint* b [[buffer(2)]], device char* y [[buffer(3)]],
                  constant uint3& shape [[buffer(4)]], uint index [[thread_position_in_grid]]) {
    uint row = index / shape.y, j = index % shape.y;
    int acc = int(shape.z);
    for (uint k = 0; k < shape.x; ++k)
        acc += int(x[row * shape.x + k]) * int(w[j * shape.x + k]);
    y[index] = as_type<char>(uchar((uint(acc) * Q_MUL + b[j]) >> 24));
}
)MSL";

[[noreturn]] void error(NSString* reason) {
    std::fprintf(stderr, "Metal test failed: %s\n", reason.UTF8String);
    std::exit(1);
}

void init() {
    gpu = MTLCreateSystemDefaultDevice();
    if (!gpu) error(@"no GPU");
    queue = [gpu newCommandQueue];
    NSData* input = [[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile];
    NSString* source = [[NSString alloc] initWithData:input encoding:NSUTF8StringEncoding];
    NSError* err = nil;
    auto lib = [gpu newLibraryWithSource:[source stringByAppendingString:@(reader)] options:nil error:&err];
    if (!lib) error(err.localizedDescription);
    expansion = [gpu newComputePipelineStateWithFunction:[lib newFunctionWithName:@"expand_model_kernel"] error:&err];
    if (!expansion) error(err.localizedDescription);
    linear = [gpu newComputePipelineStateWithFunction:[lib newFunctionWithName:@"expand_linear"] error:&err];
    if (!linear) error(err.localizedDescription);
    product = [gpu newComputePipelineStateWithFunction:[lib newFunctionWithName:@"layer"] error:&err];
    if (!product) error(err.localizedDescription);
    if ([lib.functionNames containsObject:@"strassen"]) {
        strassen = [gpu newComputePipelineStateWithFunction:[lib newFunctionWithName:@"strassen"] error:&err];
        if (!strassen) error(err.localizedDescription);
    }
    std::printf("Metal device: %s\n", gpu.name.UTF8String);
}

id<MTLBuffer> buffer(size_t size) {
    auto buf = [gpu newBufferWithLength:size options:MTLResourceStorageModeShared];
    if (!buf) error(@"allocation failed");
    return buf;
}

void finish(id<MTLCommandBuffer> cmd) {
    [cmd commit];
    [cmd waitUntilCompleted];
    if (cmd.status != MTLCommandBufferStatusCompleted) error(cmd.error.localizedDescription);
}
} // namespace

void check_metal(const uint8_t seed[32], unsigned l, const uint32_t* w,
                 const uint32_t* b, const uint32_t* p, const uint32_t* cb) {
    @autoreleasepool {
        if (!gpu) init();
        const unsigned in = amx::in_width(l), out = amx::out_width(l);
        const unsigned blocks = in * out / 32;
        const unsigned args[] = {in / 32, blocks, out, (l && l < 5) ? amx::kHiddenOffset : 0u};
        auto sw = tpow::seed_words(seed);
        auto mw = tpow::make_prg_midstate(sw, tpow::stream_w(l));
        auto mb = tpow::make_prg_midstate(sw, tpow::stream_b(l));
        for (unsigned mirror : {1u, 0u}) {
            const unsigned buffers = mirror ? 4 : 2;
            auto cmd = [queue commandBuffer];
            auto enc = [cmd computeCommandEncoder];
            [enc setComputePipelineState:(mirror ? expansion : linear)];
            [enc setBytes:&mw length:sizeof(mw) atIndex:0];
            [enc setBytes:&mb length:sizeof(mb) atIndex:1];
            for (unsigned i = 0; i < 4; ++i) [enc setBytes:args+i length:4 atIndex:2+i];
            const uint32_t* expected[] = {w, b, p, cb};
            id<MTLBuffer> dst[4];
            for (unsigned i = 0; i < buffers; ++i) {
                dst[i] = buffer((i % 2 ? out * 4 : in * out) + 4);
                std::memset(dst[i].contents, 0xa5, dst[i].length);
                [enc setBuffer:dst[i] offset:0 atIndex:6+i];
            }
            [enc dispatchThreadgroups:MTLSizeMake((blocks + out / 8 + 255) / 256, 1, 1)
                threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
            [enc endEncoding];
            finish(cmd);
            for (unsigned i = 0; i < buffers; ++i)
                if (std::memcmp(dst[i].contents, expected[i], dst[i].length))
                    error([NSString stringWithFormat:@"mirror %u layer %u buffer %u mismatch", mirror, l, i]);
            weights[l] = dst[0];
            biases[l] = dst[1];
        }
    }
}

void metal_digests(const uint8_t seed[32], uint64_t first, unsigned count, uint8_t* result) {
    @autoreleasepool {
        const unsigned rows = count * 16;
        id<MTLBuffer> act[] = {buffer(rows * amx::width), buffer(rows * amx::width)};
        auto sw = tpow::seed_words(seed);
        auto mid = tpow::make_prg_midstate(sw, tpow::STREAM_X);
        for (unsigned i = 0; i < count * 32; ++i) {
            auto* words = static_cast<uint32_t*>(act[0].contents) + i * 8;
            tpow::prg_block_mid(mid, first * 32 + i, words);
            for (int j = 0; j < 8; ++j) words[j] = tpow::bswap32(words[j]);
        }
        auto cmd = [queue commandBuffer];
        id<MTLBuffer> mismatch[4];
        for (unsigned l = 0; l < 6; ++l) {
            unsigned shape[4] = {unsigned(amx::in_width(l)), unsigned(amx::out_width(l)),
                                 (l && l < 5) ? amx::kHiddenOffset : 0u, 0};
            auto enc = [cmd computeCommandEncoder];
            const bool paired = strassen && l >= 1 && l <= 4;
            [enc setComputePipelineState:(paired ? strassen : product)];
            if (paired) {
                mismatch[l-1] = buffer(sizeof(uint32_t));
                *static_cast<uint32_t*>(mismatch[l-1].contents) = UINT32_MAX;
                [enc setBuffer:mismatch[l-1] offset:0 atIndex:5];
            }
            [enc setBuffer:act[l & 1] offset:0 atIndex:0];
            [enc setBuffer:weights[l] offset:0 atIndex:1];
            [enc setBuffer:biases[l] offset:0 atIndex:2];
            [enc setBuffer:act[1 - (l & 1)] offset:0 atIndex:3];
            [enc setBytes:shape length:sizeof(shape) atIndex:4];
            [enc dispatchThreads:MTLSizeMake(rows * shape[1] / (paired ? 4 : 1), 1, 1)
                threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
            [enc endEncoding];
        }
        finish(cmd);
        if (strassen) {
            for (unsigned l = 1; l <= 4; ++l) {
                uint32_t bad = *static_cast<uint32_t*>(mismatch[l-1].contents);
                if (bad != UINT32_MAX)
                    error([NSString stringWithFormat:@"Strassen layer %u group %u mismatch", l, bad]);
            }
            std::printf("ok Strassen %u exact hidden sums\n", rows * amx::width * 4);
        }
        auto dm = tpow::make_digest_midstate(sw);
        for (unsigned i = 0; i < count; ++i)
            tpow::unit_digest_512_mid(dm, first + i, static_cast<uint32_t*>(act[0].contents) + i * 128,
                                      result + i * 16);
    }
}

"""Instrument the hidden CUDA control flow. Does not emulate PTX or thread timing."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
src = (root / "tpow_solver.cu").read_text()
start = src.index("uint2 first_bias[4]{};")
end = src.index("if constexpr (HEAD) {", start)
loop = src[start:end]
# Leave waits, descriptors, fence markers and releases in their original order.
# Replace only the assembly statements and the unrelated transfer payloads.
copy = loop.index("// Use the L1-prefetched projection")
loop = loop[:copy] + "check_scratch();\n" + loop[loop.index("\n            }", copy):]
loop = loop[:loop.index("if (!HEAD && t == 15)")] + loop[loop.index("cute::warpgroup_wait<0>();"):]
loop = re.sub(r'asm volatile\("[^"]+" ::: "memory"\);', '(void)0;', loop)
loop = re.sub(r"#if TPOW_W5_PREFETCH.*?#endif", "", loop, flags=re.S)
assert "asm " not in loop
assert loop.count("warpgroup_fence_operand(v)") == 2
assert loop.count("warpgroup_arrive();") == 1
assert len(re.findall(r"\bc\b", re.sub("//.*", "", loop))) == 3

test = r"""
#include "schedule.cuh"
#include "wire_layout.h"
#include <cassert>
#include <cstdio>
#include <utility>
using namespace tpow_schedule;
#define TPOW_HEAD_RED 0
#define TPOW_HEAD_WGMMA 1
#define TPOW_W5_PREFETCH 0

enum Fault { good, no_fence, bad_wait, early_access };
struct Failure { const char *why; };
void require(bool ok, const char* why) { if (!ok) throw Failure{why}; }

struct Trace {
    Fault fault;
    unsigned markers=0, fences=0, stages=0, products=0, commits=0, retired=0, releases=0, scratch=0;
    void access() {
        require(retired == commits && products == retired * 4, "accumulator in use");
    }
};
Trace z{good};
namespace cute {
void warpgroup_fence_operand(uint32_t&) {
    z.access();
    ++z.markers;
}
void warpgroup_arrive() {
    require(z.markers == 128 && !z.products, "initialization order");
    if (z.fault != no_fence) ++z.fences;
}
void warpgroup_commit_batch() {
    require(z.products == 4 * ++z.commits, "bad group");
    if (z.fault == early_access) z.access();
}
template<unsigned N> void warpgroup_wait() {
    const unsigned keep = N == 2 && z.fault == bad_wait ? 3 : N;
    require(z.commits >= keep && z.commits - keep >= z.retired, "bad wait");
    z.retired = z.commits - keep;
}
}
template<int M, int N> void release_stage(unsigned, unsigned slot) {
    require(slot == z.releases % 2 && z.retired >= 2*(z.releases+1), "premature release");
    ++z.releases;
}
void check_scratch() {
    require(z.retired >= 31, "projection overwrites live operand");
    ++z.scratch;
}

template<bool HEAD> void run(int wg, Fault fault) {
    z = Trace{fault};
    constexpr unsigned iter=0, ready=0, release=0, kStages=2, M=2, N=8;
    const unsigned ax=65536+wg*512, bw=65536+1536;
    constexpr auto high = wire::descriptor_high<TPOW_W_SWIZZLE>();
    struct uint2 { unsigned x,y; };
    uint32_t c[128]{};
    auto issue = [](unsigned it,unsigned t) {
        require(it*16+t == z.stages+1, "prefetch");
    };
    auto wait_stage = [](unsigned addr,unsigned parity) {
        require(addr == (z.stages%2)*8 && parity == (z.stages/2)%2, "wrong TMA phase");
        require(z.products == 8*z.stages, "incomplete stage");
        ++z.stages;
    };
    auto mma = [&](uint64_t x,uint64_t w,uint32_t* dst,bool add,std::make_index_sequence<128>) {
        require(z.fences == 1 && z.markers == 128 && dst == c && add, "missing opening fence");
        unsigned j = z.products%4, p = (z.products/4)%4;
        unsigned delta = (p ^ unsigned(HEAD)) * kPanelBytes / 16;
        require(z.stages == z.products/8 + 1, "missing stage wait");
        require(x == ((2ull<<62 | 32ull<<32) | (ax+delta+j/2*256+j%2*2)), "X descriptor");
        require(w == (high | (bw+delta+j*512)), "W descriptor");
        ++z.products;
    };
""" + loop + r"""
    (void)first_bias;
    z.access();
    if (HEAD) release_stage<M,N>(release,1);
    require(z.stages==16 && z.products==128 && z.commits==32 &&
            z.markers==256 && z.releases==16 && z.scratch==unsigned(HEAD && wg==2), "tile counts");
}

int main() {
    for (int wg=0; wg<3; ++wg) {
        run<false>(wg,good);
        run<true>(wg,good);
    }
    for (auto fault : {no_fence, bad_wait, early_access}) {
        try { run<true>(2,fault); }
        catch (Failure e) { std::printf("caught %s\n", e.why); continue; }
        return 1;
    }
    std::puts("ok 6 hidden paths, each 1 fence, 128 MMA, 32 commits, 16 releases");
}
"""
with tempfile.TemporaryDirectory() as tmp:
    exe = Path(tmp) / "trace"
    subprocess.run(["c++", "-x", "c++", "-std=c++17", "-Wall", "-Wextra",
                    "-Wno-unknown-pragmas", "-I", str(root), "-", "-o", str(exe)],
                   input=test, text=True, check=True)
    subprocess.run([exe], check=True)

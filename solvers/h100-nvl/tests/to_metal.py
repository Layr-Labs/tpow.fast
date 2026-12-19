"""Translate just the CUDA model kernel and its PRG dependencies to Metal."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
device = (root / "tpow_device.cuh").read_text()
dual = (root / "dual_model.cuh").read_text()
solver = (root / "tpow_solver.cu").read_text()


def section(source, start, end):
    first = source.index(start)
    return source[first:source.index(end, first)]


# Keep the SHA constants, the 11-round midstate ABI and its compression code.
src = (section(device, "constexpr uint32_t Q_MUL", "constexpr uint32_t STREAM_X")
       + section(device, "#define TPOW_SHA256_K", "TPOW_HD void sha256_iv")
       + section(device, "TPOW_HD uint32_t bswap32", "// Seed as")
       + section(device, "struct PrgMidstate", "TPOW_HD PrgMidstate make_prg")
       + section(device, "TPOW_HD void prg_block_mid", "// PRG block =")
       + section(dual, "TPOW_HD void expand_block", "} // namespace amx"))
src = re.sub(r"#if defined\(__CUDA_ARCH__\)(.*?)#else.*?#endif", r"\1", src, flags=re.S)
src = src.replace("constexpr uint32_t Q_MUL", "constant uint32_t Q_MUL")
src = src.replace("TPOW_HD", "inline").replace("TPOW_UNROLL", "")
src = src.replace("const tpow::PrgMidstate&", "constant PrgMidstate&")
src = src.replace("const PrgMidstate&", "constant PrgMidstate&")
src = src.replace("uint32_t out[8]", "thread uint32_t out[8]")
src = src.replace("uint32_t*", "device uint32_t*").replace("uint4*", "device uint4*")
src = src.replace("auto* dst", "device uint4* dst")
src = src.replace("make_uint4(", "uint4(").replace("tpow::", "")

# Bind the CUDA arguments in declaration order. Replace only the launch index.
entry = section(solver, "expand_model_kernel(PrgMidstate", "int make_model(")
signature, body = entry.split(") {", 1)
params = signature.split("(", 1)[1].split(",")
args = []
for slot, param in enumerate(params):
    ty, name = param.split()
    declaration = f"device {ty}" if ty.endswith("*") else f"constant {ty}&"
    args.append(f"{declaration} {name} [[buffer({slot})]]")
args.append("uint index [[thread_position_in_grid]]")
body = body.replace("blockIdx.x * blockDim.x + threadIdx.x", "index").replace("amx::", "")
print("#include <metal_stdlib>\nusing namespace metal;")
print(src)
print("kernel void expand_model_kernel(" + ", ".join(args) + ") {" + body)
# Specialize the same body with the CPU mirror disabled, as in GPU-only calls.
linear = body.replace("packed, cpu_bias", "nullptr, nullptr")
print("kernel void expand_linear(" + ", ".join(args[:8] + args[-1:]) + ") {" + linear)

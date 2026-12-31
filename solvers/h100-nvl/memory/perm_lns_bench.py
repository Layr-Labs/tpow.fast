#!/usr/bin/env python3
"""Compile and run memory/perm_lns_bench.cu (layer-joint quartet LNS benchmark)."""
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def find_nvcc() -> str:
    env = os.environ.get("NVCC")
    if env:
        return env
    found = shutil.which("nvcc")
    if found:
        return found
    raise SystemExit("nvcc not found; set NVCC or add CUDA to PATH")


def main() -> int:
    here = Path(__file__).resolve().parent
    solver_dir = here.parent
    src = here / "perm_lns_bench.cu"
    arch = os.environ.get("ARCH", "native")
    args = sys.argv[1:]
    if "--arch" in args:
        i = args.index("--arch")
        arch = args[i + 1]
        del args[i:i + 2]
    nvcc = find_nvcc()
    with tempfile.TemporaryDirectory(prefix="perm_lns_bench_") as td:
        exe = Path(td) / "perm_lns_bench"
        cmd = [nvcc, "-O3", "-std=c++17", f"-arch={arch}", f"-I{solver_dir}", str(src), "-o", str(exe)]
        print("# build:", " ".join(cmd), flush=True)
        subprocess.run(cmd, check=True)
        run_cmd = [str(exe)] + args
        print("# run:", " ".join(run_cmd), flush=True)
        return subprocess.run(run_cmd).returncode


if __name__ == "__main__":
    raise SystemExit(main())

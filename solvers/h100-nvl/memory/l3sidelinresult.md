# Linear 2D TMA reads for the regular L3 side weight pair

## Base and change, 2026-12-26 UTC

Working base: the public submission `c39e4a56` (validation commit `27c77d9f`),
which applies the 3-page matched X1 input TMA, exact-phase 4-page Y2 handle
grouping, and paired W2 side 5D TMA reads on top of main `4a5508a9`. Its public
validation run scored 1315.446 TOPS (78.7456% of peak, 0.5025% spread,
1417.30 MHz, 362.76 W, 64 C, 1.9858 max CPU cores, 512 conformance units and
7,182 audits clean). Those figures are the public runner's, not a local
measurement.

The regular L3 side pair (`hidden_pipe_l34_body<1,2,true,1>`) still read its
two 32 KiB weight panels with `read_side_pair<112u>`: a clock-phased split
into three `cp.async.bulk` requests (one 32 KiB request plus two pieces). The
L4 side and the supplemental L3 side already use `load_linear_back` with one
32 KiB 2D TMA request per panel through the existing `back_map` descriptor.

New switch `TPOW_L3_SIDE_LINEAR` (default 1): the regular L3 side pair now
uses the same two 32 KiB 2D TMA requests. Neighbor side pairs start on
opposite panels via `first = rq & 1`, matching the front side-pair change in
`c39e4a56`. The source addresses, destinations, total 64 KiB barrier bytes,
and panel coverage are unchanged. Set `-DTPOW_L3_SIDE_LINEAR=0` to restore
`read_side_pair`.

Hypothesis: fewer requests (2 instead of 3 per side weight pair) and less
issue/clock arithmetic on the closing side path reduce TMA/issue energy and
may raise the sustained 400 W SM clock, analogous to the front side read
change in `c39e4a56`. Unmeasured on H100.

## Verification (local host, no H100)

- Host: NVIDIA GeForce RTX 5090 (not H100), driver 620.73.04.
- Toolchain: CUDA 13.4.92 (`Build cuda_13.4.r13.4/compiler.38855100_0`),
  GCC 13.4.0 host compiler, CUTLASS v3.9.2, Rust 1.97.0. GCC 11.3.0 was also
  checked after moving the non-dependent `static_assert` in the discarded
  `TPOW_TURN_L3` branch to `#if TPOW_TURN_L3_MASK != 0`. nvcc 13.4's EDG
  front-end with GCC 11/12 previously evaluated that assertion in the
  discarded branch and failed; the preprocessor guard preserves the check when
  the mask is enabled and compiles with both GCC 11 and GCC 13.
- `tools/build-solver.sh solvers/h100-nvl sm_90a build/check-gcc11` with system
  GCC 11.3.0: `rc=0`. With GCC 13.4.0, all 69 functions had identical ptxas
  register/stack resources and identical SASS after the guard change.
- `tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8`:
  `HOST TEST OK (8 units)`.
- `tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8`:
  `HOST TEST OK (8 units)`.
- `TPOW_BUILD_SANDBOX=off tools/build-solver.sh solvers/h100-nvl sm_90a
  build/check-sm90a-l3side`: `rc=0`, 12 MiB binary.
- `nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr
  -Xptxas=-v -cubin solvers/h100-nvl/tpow_solver.cu`: 69 functions, all
  `0 bytes stack frame, 0 bytes spill stores, 0 bytes spill loads`; maximum
  168 registers; `hidden_pipe_l34<1,2,true>` 163 registers (unchanged from
  base).
- `cuobjdump -sass` diff of `hidden_pipe_l34<1,2,true>`: 5488 -> 5232
  instructions; `UBLKCP` 44 -> 11; `UTMALDG` 41 -> 63.
- Address model: all 31*16*2 `(panel, col_t, first)` cases map to the same
  `(source offset, destination offset, 32768-byte)` triples as
  `read_side_pair`.
- `python3 tools/check-repo.py`: `REPO CHECK OK`.
- `du -sb solvers/h100-nvl`: 5,929,450 bytes after this note (< 8 MiB).

## Verdict

Kept for H100 measurement. No ranked run or Yukon submission was possible in
this environment (RTX 5090 only, no Yukon credentials). If H100 shows a
regression, build with `-DTPOW_L3_SIDE_LINEAR=0` to restore the previous
three-request split.

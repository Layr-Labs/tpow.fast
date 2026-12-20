# Operand placement on the tensor cores

## Before changes, 2026-12-19 UTC

The [instruction width experiment](panels.md) compared widths that divide
256 in a three-group 192 by 256 block. Compare that same area in a 256 by
192 tile with four groups of 64. Use each geometry with activations in
shared memory and with them loaded through ldmatrix into the A registers.
In the 256 by 192 case A can instead be the weights of a transposed hidden
product. The output fragment shrinks from 128 to 96 registers and one bias
per logical output channel can be reused across multiple rows of a
transposed product. A different earlier transposed kernel in
[campaign.md](campaign.md) spilled.

Measure isolated multiplication first. The same 49152 cycles of arithmetic
apply to both shapes, since this first comparison has no quantization or
global reads between products. Retain the signed inputs, offset and
saturating operation. If sharing across four groups or using register A
reduces energy per operation enough to improve sustained throughput by
about 2%, proceed to full products. Reject stack use or slower issue
before copying any part to a worker. For the register path the expected
costs are explicit loads, pressure on the register allocator, additional
instructions and dependencies on the lifetime of the A registers. Verify
all result words against the shared operand control separately for each
shape, with fresh random data.

The first diagnostic reported 248 bytes of stack per thread for the
192-column shared case. The disassembly showed 31 pairs of local stores
and loads for addresses used in the verification path. Change those output
stores to use fixed immediate offsets from one base. Several
register-operand configurations also had C7511 or C7512, so try loading
just one or two of the eight fragments in each 256-term step.

The first immediate store attempt used a loop variable and did not
compile. Expanding it using an index sequence took the stack size to zero
in both shared cases. The RS versions loading the whole eight-fragment
step and half steps still had serialization or spills. Select only probes
without either. Static IGMMA counts equal eight per unrolled step and
there is one WARPGROUP.DEPBAR per step in all ten retained kernels. The
generated test driver names follow this table.

| Prefix | Register fragments per step |
|---|---|
| ss | None |
| l | First |
| h | Last |
| t | First and second |
| q | First and fifth |

3 gives three warpgroups with N256, 4 gives four with N192 and transposed
inputs. The second digit in ss31 and ss41 denotes a single step per loop
instead of two. Both l cases, both h cases and t3 use a single step too.
Use random packed bytes in 224 KiB per block with four sets of input
fragments. Each K pass cycles through these panels pairing them in
different orders, giving a diagnostic without global reads. The transposed
versions swap the roles of the operands, including the relative order of
their panels. Each block still does 192 by 256 output terms with 4096
products each. The 132-block grid works on randomized inputs generated at
launch. These tests are separate from the solver.

## Results

Same H100 NVL at 310 W, 595.112.07, EPYC host, control and date as the
[overlap experiment](returntiming.md). CUDA 12.8.93, sm_90a.

```
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I "$src" -I "$TPOW_CUTLASS_DIR/include" --expt-relaxed-constexpr -Xptxas=-v --cudart shared power63c.cu -L "$root/lib" -o "$tmp/bin128/power63c"
timeout -k3 54 /workspace/scope/power63c 3584 18 631831 ss3 ss4 ss31 ss41 q3 l3 l4 h3 h4 t3 > data
timeout -k2 18 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/power63c 1 0 633783 ss3 ss4 ss31 ss41 q3 l3 l4 h3 h4 t3
```

All ten variants agreed in all 6488064 32-bit outputs after mapping
fragments back to the original row and column coordinates. The control
matched 256 independent CPU dot products on each of three random inputs.
The check was repeated on three new inputs under memcheck with no errors.

The rates below count the work of the diagnostic only. The first three
fields are the median block cycles per tile, maximum block cycles and
effective MHz from the median block's cycles and CUDA event interval. Each
field is the median of 18 runs. The remaining columns follow the paired
method in [panels.md](panels.md). No CPU accounting. Telemetry across the
job came to 159 samples, 1275.0 MHz, 305.37 W, 62 °C, mask 0x5.

| Test | Cycles | Max | MHz | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| ss31 | 49152.3 | 49152.7 | 1169.0 | 1264.05 | 75.67 | 3.69 | +0.165 | 0.583 |
| ss3 | 49152.3 | 49152.7 | 1173.6 | 1269.09 | 75.97 | 3.13 | +0.000 | 0.000 |
| ss41 | 49152.5 | 49152.8 | 1161.3 | 1255.74 | 75.17 | 3.67 | -0.480 | 0.576 |
| l3 | 49238.3 | 49238.5 | 1162.1 | 1254.38 | 75.09 | 4.04 | -0.603 | 0.433 |
| h3 | 49242.3 | 49242.5 | 1161.4 | 1253.57 | 75.04 | 3.68 | -0.651 | 0.477 |
| l4 | 49272.8 | 49273.0 | 1161.1 | 1252.50 | 74.98 | 2.44 | -0.815 | 0.297 |
| ss4 | 49180.5 | 49188.4 | 1160.7 | 1254.40 | 75.09 | 3.57 | -0.915 | 0.327 |
| q3 | 49156.3 | 49163.5 | 1161.1 | 1255.46 | 75.15 | 2.69 | -0.920 | 0.316 |
| t3 | 49207.3 | 49216.0 | 1161.0 | 1254.00 | 75.07 | 2.80 | -1.171 | 0.259 |
| h4 | 49270.6 | 49302.7 | 1160.8 | 1252.03 | 74.95 | 11.06 | -1.556 | 0.602 |

Reverted. The two single-step shared versions reached the same 49152-cycle
arithmetic limit to within one cycle. The three-group reduction in
unrolling did not establish a speedup. The register cases had negative
mean changes. Neither the fourth group nor the explicit register loads
reached the 2% target for a product implementation.

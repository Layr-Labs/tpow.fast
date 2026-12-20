# Sharing columns within a warpgroup, 2026-12-20 UTC

## Reason for testing

The fresh 1261.760 result by 0xChqrles,
[1f71862c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50587898723),
investigated fetching 73 copies of a uniform register.
I reviewed that revision's ten files against the public
Git tree. The ordinary main epilogue of the fixed parent
3f595331 and f765239c already resets with immediate
operands and logical instructions. Leave this unchanged.
The following test targets activity in the tensor product.

[Two strips per group](tworowspergroup.md) was an isolated
study. Horizontal N128 cost 2.831 percent in the older
environment recorded in [panels.md](panels.md). Here the
two instructions at each K position have identical B
contents and coordinates. This is possible for two groups
if the remaining one covers all 256 columns. A power gain
could disappear with extra issue overhead or a slower
recipient delaying a whole cluster. Target a 1.4 percent
gain on the first three ordinary products. The end-to-end
effect will be smaller if other work stays at the same
speed. The two configurations have equal volumes of
global reads and equal tensor operation counts in scalar
products. No benefit depends on skipping work.

## Static and CPU experiments

* k2943 to k2958, k2975 to k2982 and k3007 to k3014
  screened 32 forms. Putting the conditional on MMA width
  inside the stage produced serialization diagnostics in
  16 builds. Eight spilled. The other eight had uniform
  N128 width with a two-step unroll.
* Another 32 forms beginning at k3039 used separate loops.
  Moving the choice before initializing either fragment
  let the compiler keep one register range for both.
* k3183 through k3230 compared block roles, release paths,
  fragment order, unroll and controls with two wide paths.
  22 passed a screen including register use, stack, group
  fences, waits and quantizer register parity. k3183 kept
  the single issuer in the first group. The implementation
  k3231 drops unused variants and sets the second group of
  rows to follow the first by exactly 8192 bytes.

In the 13.4.92 sm_90a main kernel the four-stage region
of group zero spans 447 instruction slots and its
epilogue 407. The other groups span 176 per two stages
and 403 for their epilogue. These are counts of encoded
instructions, including branches. The bias loads number
16 versus eight in these two paths. Both builds use
163 registers. Both have 32 operations of width 256 in
the first body and 32 of width 128 in the second. The
latter alternate R24 and R88 sixteen times with no
intervening accumulator wait inside a group. CUDA 12.8.93
also reports C7519 compiler-inserted warpgroup fences
across the solver. No C7511 serialization occurs. The
runner-version 13.4.92 build has neither diagnostic.
All 31 kernels in both local builds have zero stack
and local memory. Comparing the complete instruction
words to 3f595331, 19 bodies are identical. Twelve
hidden instances compiled differently, including eleven
outside the new path. This prevents attribution of every
timing change to the partition.

Three complete signed products included two full-byte
random cases and a constant extreme input. The CPU test
read the issue sequence and epilogue from the solver,
calculating independent expected dots and addresses.
It exercised 603979776 signed multiplies, 18874368
partial contributions and 1920 tensor operations. The
nine negative tests included wrong descriptors, perturbed
operand layout, destination stride, accumulator order,
bias and reset. The original-width check covered 368640
descriptor pairs. For group two the oldest two committed
batches of four are retired before returning the even
stage. The remaining two must retire before returning
the odd stage. Checked all 10240 commits per block
and 2048 gates with three failing controls. No change
to sender phases, peer sets or transfer order.

The graph and copy tests covered 10868736 projection
events, 10452992 ordinary events, four cyclic controls,
64438272 requests and 15 transfer controls. The stream
replay covered 811008 settings, 55148544 grid launches
and ten failing controls. No local GPU or driver is
available on the GCC 13.3 host. Score, peak fraction,
spread, clock, power, temperature and CPU utilization
require a device run. The two staging host tests passed
eight units each and the sandbox reproduced 31 out of
31 CUDA 12.8.93 instruction bodies.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All commands above use a separate checkout with the
experimental source. The build directory is outside it.

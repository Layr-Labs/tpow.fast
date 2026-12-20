# Sharing a column half across two groups of rows

## Objective

Start with my 3f595331 at 1257.295 TOPS. That test used
a 768-row activation band, paired 32 KiB weight halves
and four equal requests of 16 KiB per weight column in
the large full grid. Keep those, the 0124563 order and
the common starting K position. Change how threads
consume the operands after shared memory is ready.
The target is lower switching in the repeated product
and fewer bias reads. The risk is that additional tensor
instructions or the extra code make a slower group
delay the other readers of its cluster.

This is the full implementation of an earlier isolated
study in tworowspergroup.md. An older horizontal N128
case lost 2.831 percent as described in panels.md.
That case divided all three output strips horizontally.
Here the first strip retains its original width. The
other two strips are partitioned vertically so that two
adjacent tensor instructions use the very same weights.
I do not assume that successive identical B operands
produce a power saving. The official measurement is
needed to test that hypothesis.

## Coverage and dependencies

In the first three ordinary products only the full
four by four launch takes the new path. In each block,
group zero covers rows 0 through 63 and all columns.
The next two groups cover rows 64 through 191 with
columns 0 through 127 and 128 through 255 respectively.
The rectangles are disjoint and cover all 49152 outputs.
Every output still consumes 4096 signed byte pairs and
receives the original integer bias and high byte conversion.
The mapping is independent of every input value.

At each K32 position the two vertical groups use their
own B descriptor twice. The A address moves by a 64-row
strip for the second multiplication. The shared offsets
of these strips are 512 and 1024 units of 16 bytes.
The two weight halves within each panel start 256 units
apart. Each direction keeps the existing swizzle and the
original K traversal. The first 64 accumulator words
per thread belong to the lower numbered row strip.
The others belong to the next strip. This changes their
bias selection and their destination advance to 8192
bytes for the vertical case. The four bias vectors per
quarter can serve both strips. Group zero, short paths,
middle, side and projection keep the original mapping.

Group membership is fixed before creating a live
accumulator. The width choice inside the stage produced
serialization during early compiler tests. Each branch
now owns its own complete loop. The first group issues
the next stage and sends the returns. Each other group
contributes a single warp to the same 96-thread gate
after using the stage. For those groups eight operations
are committed per 128 reduction terms. Group one waits
for all batches on each step. After an even and an odd
step group two can have four batches outstanding. A
wait for two or fewer retires the earlier step before
its release. The second release follows a wait for zero.
The step 15 stagger uses both reader groups as before.
The end barrier stays outside the independent loops.
There is no change in sender masks, barrier counts,
warm weights or projection reduction order.

## Evidence

With CUDA 13.4.92, sm_90a, the issuer path has a
447-slot four-step loop and the vertical path has a
176-slot two-step loop. The original 16 wide shared
bias reads fall to eight in the latter epilogue.
I inspected both CUDA builds for 32 instructions at
each width in their respective unrolled loops. The
narrow operations alternate bases R24 and R88. The
wide path always starts at R24. Maximum outstanding
batches, release participation and assembly wait
depths agree. Both builds use 163 registers for this
kernel. Six C7519 compiler fence notices occur in the
12.8 build across all kernels. Neither C7511 nor C7519
occurs in the 13.4 build. In each build 19 of the 31
kernel bodies are identical to the parent. The other
eleven hidden instances outside the intended change
also differ in code generation, so even a clear gain
would need further isolation.

A CPU replay checked all 603979776 signed products
of three full block outputs and the disposition of
every K32 contribution. Two cases used independent
full-range random bytes. The third used minus 128 and
plus 127 throughout. I compared all 18874368 written
bytes from both epilogue paths across all 16 columns
of four tiles, including the addresses consumed by
the next layer. Nine negative controls failed as
intended. A separate check counted 10240 committed
batches and 2048 gates per block, detecting excessive
wait depth, early release and a duplicate participant.
The transfer tests covered 64438272 requests and
4027392 tiles. The host replay covered 811008 settings
and 55148544 grid launches. These models cannot
establish device timing or hardware synchronization
by themselves. See verticalstrips.md for details.

## Credits and unchanged work

The four-row results from ce089314 and f70e021d
motivated the tests above. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
public comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fixed order of whole clusters follows the prior
measurements in panels.md and placement.md. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 31 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.

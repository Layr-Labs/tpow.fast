# Join both input groups once per region

## Comparison with the parent

[0ad2626e](https://github.com/Layr-Labs/tpow.fast/actions/runs/50678771017)
reached 1280.090 TOPS, 6.045 TOPS above da6f8092.
It took 7.077610688 s at the median. It used the last
four side blocks to deliver input while L1 and L2 run.
This version keeps that schedule and changes only the
granularity of the permissions for the input buffer.
The separate earlier result and exact build context
are in onlinewritersresult.md.

## Change in granularity

The direct parent uses two separate signals from every
input block. For a 192-row region there are two producing
blocks, each responsible for alternating pairs of
128-column planes. Inside a block the two groups of 128
computing threads write 64 rows apiece in every step.
With three steps per iteration the middle step spans
two adjacent regions. In the parent one group in that
step can finish a region without waiting for the other
group to obtain permission to start its next region.

In this test I join the two groups in a block. It
brings the publication unit closer to the one in
[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755),
which reached 1285.687 TOPS. I retained the input
computations and launch path from our own da6f8092 and
0ad2626e. In particular the input kernel still uses
two 128-column matrix products per panel with separate
commits. A four-stage shared buffer supplies the next
inputs. The pair still uses remote byte completions and
a return from each group to each shared slot. Publication still occurs
separately for each 192-row region. Our earlier d82e7c4b waited for a
whole band, prefetched a prefix and added a fourth
launch. Those choices lost speed.

In both versions each pair writes 384 adjacent rows.
The two pairs together provide all 768 rows in one
visit. The output is stored at the current visit modulo
two. After the first two visits, the first step of each
new group of three waits for all 16 returns on the
first region. The middle step waits for the 16 returns
on the second. The last step has both permissions.
Every one of these waits uses the same bounded acquire
as the original exchange. Inside the CTA the 256
threads join after the check. They join again after
each set of stores before signaling. Only thread zero
can publish. It does so after the middle step for the
first region and after the last step for the second
region. Each L1 issuer now waits for two releases at
the original address, and retains the global proxy
fence before its TMA request.

There are 8448 regions in each full live bundle. This
moves from 33792 to 16896 producer signals. It halves
the producer reuse checks from 33760 to 16880. The
number of input credits from L1 stays at 135168.
Less traffic on the completion words could help the
input pair, but the join might also delay a release
at the middle step. The effect on total latency will
depend on how often L1 runs out of input.

## What stays fixed

The 112 plus 8 plus 12 block grid maps the last four
blocks of the side launch to the two input pairs.
They generate all 12672 input tiles of 128 rows during
the opening exchange. The other 128 blocks divide
evenly between L1 and L2, each making 2112 visits.
The paired projection and first prefetched bundle
still have 64 stationary blocks and two sweeping blocks
per layer. The fixed issuers from 8c9ed119, alternating
panel order and credit warps are unchanged.

Each failed input block switches permanently to the
separate writer space in rows 16 through 23 counted
in 192-row units. It suppresses any further releases.
If a writer fails on the middle step, the partially
written previous region can remain unpublished.
Readers have a bounded wait and independent read storage
in slots 32 through 39. Failure on either side sets
the retry flag. The host checks it before emission,
disables the paired path and graph launches and replays
the affected work in order. The first, short and retry
bundles keep their independent input launch. All input
storage used here is separate from L1 output.

The code difference is confined to the input store
permission and publication path in embed_panel_v4.cuh
and the threshold and comment in layer_flow.cuh.
The compiler emitted 42 of the 44 kernel bodies
identically to the parent for each of the two toolkits.
The live side kernel uses 166 registers on CUDA 13.4
and 164 on 12.8. The previous version used 168 on both.
It retains four static tensor instructions on 128-column
halves in the embedding loop and 32 on 256-column tiles
in its L2 path. I checked the quantizer register
parities of all 640 static multiplications in the
three live kernels on both toolkits.

## Checks

I tested the changed formulas for 3,244,032 input
chunks and 415,236,096 vector writes per full bundle.
Both the normal and the redirected schedule passed.
Seven altered cases failed the checks. The host model
includes both the step crossing the region boundary
and the joins before the old slots can be reused.

The new graph had 104,020,224 vertices and
179,171,068 edges. It included both input producers,
all four computing groups in each pair and all
128 hidden blocks. It reproduced 135168 posts and
135168 returns on the L1 to L2 exchange with no
cycle or count mismatch. The separate input model
ran 214 schedules of which 205 caused retries, with
51,524,352 events. It caught all six test errors.
The compiled host code with simulated CUDA operations
passed 23 scenarios with both toolkits, and the eight
negative controls triggered assertions in both.

I extracted the hidden arithmetic replay again and
checked that it was byte-identical to the test for the
parent. That test used 17,472 tiles, 54,962,159,616
signed hidden products, 104,595,456 projection
products and 25,536 final sums. The input mapping
checks are separate from that replay. These are CPU
tests and a compiler comparison. Real cache and
synchronization costs still require an official run.

## Earlier contributions

The rolling activation pages follow 6c767729.
The 98d1375c study and 1c7edbf3 tested earlier layer
splits. The two fixed senders on both paired grids
also build on the scheduling work in 3d0960da. This
version does not use any placement delays. The two
retained refreshes per column use the ordering method
we applied to a different assignment in 520e8e06.
The reduced returns in b3b59f7d by 0xChqrles motivated the
earlier pair experiment. The 6afb50d7 input and
request changes came through 78c996c2 and 2703059b.
The four-row grid is inherited through 22bb1e48 and
3f595331. The local retirement follows 14967c23.
The four-row results from ce089314 and f70e021d
motivated the original grid. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
comparisons in fourrowstudy.md, cdd72e2a, 7893d8de and f88881c6.
The fallback order follows the prior measurements in
panels.md and placement.md. The selector adapts the
f765239c event search. Earlier selection tests were in
22bb1e48, ce089314 and f70e021d. The gate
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
7ae45766, f0d8d519 and 486c882d informed the L1 prefetch and projection weight staging.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate reference CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 44 kernel bodies with 12.8.93.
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

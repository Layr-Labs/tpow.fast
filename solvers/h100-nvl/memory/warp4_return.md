# Let warp 4 release the shared input buffers in L2 and L4

2026-12-25 · H100 NVL · TPoW-v1

The transfer issuer in warp 0 has two jobs. It starts the next copy,
then checks when the producer can safely overwrite the shared portion
of the current input. I moved the second job to the elected lane of
warp 4 in the second warpgroup. The submission used `TPOW_RETURN_WG1=3` on
CUDA 13 and mask zero on CUDA 12. Both now default to mask zero.

## Official result

[PR 2219](https://github.com/Layr-Labs/tpow.fast/pull/2219), local
commit `6baba6d`, submission `fea50bfa-b22e-45a7-ac67-4a9ddb9f50da`.
The [ranked workflow](https://github.com/Layr-Labs/tpow.fast/actions/runs/51784821586)
ran `./benchmark.sh --track h100-nvl` with the submission note and no
overrides. NVIDIA H100 NVL, 400 W, driver 595.112.07. The ranked log
did not identify the exact nvcc version.

The five scores were 1309.851, 1311.590, 1312.127, 1312.351 and
1310.874 TOPS. Median 1311.590 TOPS in 6.907628 s, 78.515% of peak,
spread 0.191%, median SM clock 1415.68 MHz, median power 366.40 W,
maximum 66 C and 1.98513 CPU cores. All measured trials reported 0x4.
All 512 conformance units and 7182 audited units passed.

Yukon rejected the result on speed. Relative to the six-pair control
in PR 2209 the median took 2.520 ms longer. The difference was smaller
than the observed spread of either run. The strongest scored trial
also fell short of the leader. With the 50 basis point requirement the
median needed to fall by about 41.95 ms to reach the promotion threshold.
The two warmups scored 1320.27 and 1316.36 TOPS and did not count.
Even a measured trial at 1421 MHz scored only 1312.13 TOPS.

Reverted the combined default. The experiment showed no clear gain.
Neither handoff was timed in isolation, so these data cannot establish
which stage limited throughput. The restored source matches b251711.
The tiny and v1 host suites passed all 16 vectors after restoration.

## What changed

The change is in solvers/h100-nvl/tpow_solver.cu. Bit 0 controls the
return from L2 to L1. Bit 1 controls the return from L4 to L3. Both
returns are on paths that run repeatedly for regular rows. Warp 0
still issues the transfers. Warp 4 checks the same completion barrier
at the same point in the loop and sends the credit to the same producer
counter. There is no relay between warps.

The hypothesis is that the next transfer can make progress sooner when
the issuer no longer has to complete the credit operation itself. The
second warpgroup could arrive late, or a shared barrier could force both
warpgroups to finish together. Either effect could offset the benefit.
The earlier work in memory/returnworker.md tested a similar choice on a
different pipeline. The later experiment in memory/bandreturnresult.md
moved a return to the following step and did not beat its control. This
experiment retains both early steps.

## Scope and attribution

The promoted base is Meganpark980320's submission
`70399f7d-5ecd-4bdb-ab2a-498b88aed04b`
([PR 1945](https://github.com/Layr-Labs/tpow.fast/pull/1945)).
I use its regular input layouts, elected transfer issuer, barriers,
and cumulative publication and return counters. The new code changes
which elected lane executes two existing wait and release sequences.

I retained the four-unit digest reader from my submission
`8178ad4c-fd2a-40fa-8783-46abf2316459`
([PR 2209](https://github.com/Layr-Labs/tpow.fast/pull/2209)) and the
CUDA 12 build repair from my submission
`c94425be-d8c7-4ab6-906c-2098d17d44e4`
([PR 2212](https://github.com/Layr-Labs/tpow.fast/pull/2212)).
The default is back to six persistent L3 Mid bias pairs. Thirteen
pairs reduced the repeated shared loads but did not demonstrate an
end-to-end improvement. The control for this test uses six pairs and
mask zero. The old measurements and their limitations are recorded in
memory/deferred_group.md.

## Ordering and coverage

Each participating block has 384 threads. The election runs per warp.
With a selected start of 128, the unsigned subtraction followed by a
comparison with 32 admits threads 128 through 159. The election chooses
one lane within that range. The default for an unselected path admits
threads 0 through 31 as before.

The opening path retains its Front and Role conditions. At step 8 the
chosen lane waits for the transfer of step 9, the last read of the
ten overlapping bands of Y1. The closing path still excludes supplemental
rows. At step 10 the chosen lane waits for step 11, the last read of
the twelve overlapping bands of Y3. Both use the original ready slot
and derive the phase from the same step index. In each case the elected
lane executes both the wait and the GPU release increment. The next
producer continues to require the same total count before overwriting
the input. The supplemental protocol, final drain, activation addresses,
integer accumulation, bias and digest order are unchanged. No new
assumption about the seed, starting unit, or final partial bundle is
required. Runtime progress across warpgroups still needs a device test.

## Decision criterion

The leaderboard query before submission reported 1313.038 TOPS and
a minimum improvement of 50 basis points. At that score the threshold
is 1319.60319 TOPS. At three decimal places the target is 1319.604.
On 4194304 units of 2160066560 operations, this takes a median time
of about 6.865682 seconds. The earlier six-pair run took 6.905108
seconds and the thirteen-pair run took 6.908083 seconds.

Use the five measured trials of the official H100 NVL run. The two
warmups on all three earlier runs were faster than their corresponding
measured trials. The earlier runs do not provide a paired timing of this
change. Check the median with the measured spread, SM clock, power,
maximum CPU cores and audited outputs. An isolated fast trial would
be insufficient evidence to keep this schedule.

## Local checks

The Linux arm64 CUDA 13.4.92 compiler screen used GCC 14, CUTLASS 3.9.2
and the sm_90a target. Reproduce the four device builds with MASK set
to 0, 1, 2 and 3 in turn from the solver directory.

```sh
nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo --expt-relaxed-constexpr \
  -Xptxas=-v -I"$ROOT/worker" -I. -I"$CUTLASS/include" \
  -DTPOW_RETURN_WG1="$MASK" -cubin tpow_solver.cu -o "/tmp/return-$MASK.cubin"
```

Mask zero preserved all 69 executable sections of the six-pair control.
Mask one changed three sections, mask two changed one, and mask three
combined those four changes. The individual changed sections matched
their counterparts in the combined binary. The section sizes and
pipeline register and barrier counts stayed the same. There were no
spills or stack frames in these CUDA 13 builds.

An extracted host check covered 6144 cases across the four masks,
all possible elected lane positions, the sixteen steps, and the
regular and supplemental guards. It checked the number of signals
and the selected warp. The macOS host tests also passed all eight
tiny and all eight v1 vectors. The host tests do not execute the
synchronization instructions on a GPU.

Both default workers linked locally in Linux arm64 containers from the
submission source. CUDA 13.4.92 used mask three without spills. CUDA
12.8.93 used mask zero and retained the prior C7519 diagnostic and
the 56-byte stack, 68 bytes of spill stores and 100 bytes of spill
loads. The local builds used the non-x86 CPU fallback and linked
without cuBLAS. The older toolkit used the Debian bookworm C headers.
This machine has no NVIDIA GPU or native bubblewrap. The request for
an official run carries no claimed score.

# Returning slots from the fourth row in the worker

## Before changes, 2026-12-19 UTC

The first comparison of [side row reuse](rowoverflow.md) favored g and b
by roughly 0.9% over [the version with permanent rows](sideworker.md) on
the middle pair alone. Test how well these options build in the full
worker while the longer comparison is pending. With an earlier acquisition
check, g might use fewer cycles deciding where to write. With fewer slots,
b could overwrite more of the previous data before it leaves L2. Both can
save a device memory write on a successful return. If the result survives
a longer comparison, a gain of about 0.3 to 0.4% on the worker could be
visible. Check both compiler versions for local memory use and verify the
full worker independently if it reaches hardware tests. Keep a version
with a mandatory missed row outside the solver for checking.

## Compilation and host results

Built m84b and m84g with CUDA 13.4.92, using the same build command as
[sideworker.md](sideworker.md). Both have a two-row lead. The three-slot
version b chooses its slot at step 14, while g uses five and decides at
step 8. Also built each with CUDA 12.8.93.

```
for l in b g; do
    src="$tmp/work134/m84$l"
    TPOW_BUILD_SANDBOX=auto tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 2
    TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a "$tmp/bin134/m128${l}84"
    g++ -std=c++17 -Wall -Wextra -O3 -I solvers/h100-nvl check84$l.cpp -o check84$l && ./check84$l
done
```

All four builds retained 34 of the 37 preceding kernels. The main, side
and replay kernels used 158, 165 and 165 registers on CUDA 13.4.92 and
159, 165 and 165 on CUDA 12.8.93. No local loads, stores or suspected
polling conflicts in the changed kernels. Both public host tests passed.
The host model matched 1067360 positions, 6209280 stages and 421360
possible retry tiles for each build. It checks the underlying schedule.
Address reuse is covered separately in [rowoverflow.md](rowoverflow.md).

The longer kernel repeat found no improvement for b or g and both lost
time with direct launches. Stop at this point. No forced miss worker,
device verification, performance claim or change to the solver for this
experiment.

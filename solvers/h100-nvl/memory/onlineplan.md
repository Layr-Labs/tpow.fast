# Waiting independently at each half of a 192-row boundary

## Working prediction, 2026-12-20 UTC

[71de2f3a by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50676167755)
was promoted at 1285.687 TOPS on the H100 NVL at 400 W,
driver 595.112.07 and CUDA 13.4. The five-trial median
was 7.046796891 s, 76.9642 percent of the dense peak.
The spread was 0.4410 percent, clock 1399.86 MHz,
power 370.30 W, peak temperature 66 C, CPU at most
1.96993 cores, and the throttle mask was 0x4.
All 512 reference results and 7182 audited units agreed.
The public run archive 17386780691 and source files
matched the published archive digest and tree blobs.
That score raises the promotion threshold to
1292.115435 TOPS or 7.011738710 seconds.

This changes the interpretation of our d82e7c4b. The
new implementation uses four embedding blocks as in that
earlier attempt but packs them into the same launch as
the eight side readers. It removes the initial prefix from
later full bundles and makes each 192-row strip ready
independently. The measured result includes the choices
from 3d0960da and be2274ea by 0xChqrles and four return
slots for the two physical stages. The notes report
separate matched experiments on H100 NVL and SXM. The
gain on NVL did not carry over to SXM.

Plan to retain our own da6f8092 execution and safety
invariants. Replace its standalone input on later full
bundles with these four blocks. Each of the 64 blocks
on either side visits 2112 times instead of splitting
work between 64 fixed and two sweeping blocks. This costs
about 3.125 percent more visits per fast block in the
opening pair. The potential payoff is eliminating a full
bank traversal and concurrent delivery of the input.
Expect around half to one percent overall by comparison
with the promoted version's control study. A larger
gain is necessary to win. A separate opportunity comes
from the wait for the next strip in the middle input
step. The 64-row groups have different readiness
conditions and already release shared slots separately.
Give each group independent permission to store and
publish, then check whether the extra release traffic
is worth it. All exchanges must retain a finite bound,
fail into disjoint storage and allow an ordered retry.
No local device timing is available.

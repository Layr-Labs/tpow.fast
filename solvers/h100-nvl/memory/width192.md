# A 256 × 192 tile with no padding

## Geometry

I tried a second rectangular geometry after the [384 × 128 experiment](rectangular.md). A width of 192 leaves an incomplete sector in a 4,096-channel row. I split the row into 3,072 and 1,024 channels and assigned the two ranges to different cluster shapes.

* Six 16-block clusters compute the first range using 256 × 192 tiles. With a 2 × 8 cluster, two adjacent clusters cover 512 rows by 3,072 channels. The six clusters cover 1,536 rows per iteration.
* Three 8-block clusters and four side pairs cover the last 1,024 channels of those same 1,536 rows using the original 192 × 256 tiles. The first three clusters cover 1,152 rows. The side pairs cover 384.
* The remaining two side pairs cover the supplemental 6,144 rows in the original order. This accounts for all 132 SMs and all 202,752 rows after 128 iterations.

The new block has 512 threads in four warpgroups. Each thread carries 96 int32 accumulators. Each stage contains two 32 KiB X and 24 KiB W panel pairs. One 64 × 128 X fragment goes to the eight blocks in a row. One K128 weight sector goes to the two blocks in a column. Stationary weight turns retain two of sixteen stages. Two generations of empty barriers separate remote releases across the retained turns.

The output keeps the existing 384-row SW64 layout. A weight conversion kernel copies three 2 KiB subplanes per K32 sector. It uses 48 MiB for all four hidden matrices. The projected path copies the two W5 panels intersecting each 192-channel group into a consumed 8 KiB X slot. Six register-source tensor multiplies then start at either K0 or K64 within the pair.

## Checks and boundaries

This is a development probe outside the submitted worker. It has no ranked throughput result. CUDA 13.4.92 compiled the K256, two-step-unrolled SM90a kernels with CuTe 3.9.2. The regular kernel used 124 registers, the projected kernel 127, and the converter 10. All were spill-free with no stack. The limit at 512 threads is 128 registers.

The host model checked 6,144 weight pages, 786,432 weight vectors, 4,718,592 regular output positions and 589,824 W5 addresses. It verified 393,216 stages and 3,538,944 acknowledgement edges across the regular and projected schedules. It checked the combined grid for coverage and rejected 11 injected errors.

The CUDA 12.8.93 arithmetic replay used a GTX 1070 Ti and DP4A. A first compile included two copies of the schedule header. I corrected the include paths and verified the mixed-width writes and W5 partials against Rust. The 512 conformance, 512 boundary and 792 terminal digests all matched. The replay caught all eleven corruptions, including changes to both the ordinary and alternate weight images. It does not execute WGMMA, multicast, or the Hopper synchronization protocol.

## Traffic estimate

The counts cover four products and projection. They exclude the input embedding and once-per-seed weight conversion. The right column is the combined schedule, including its 192 × 256 edge blocks.

| Bytes per grid | Ordinary | Mixed widths |
|---|---:|---:|
| Requested W | 33,866,907,648 | 28,223,471,616 |
| Requested X | 8,856,305,664 | 11,272,224,768 |
| Requested global and outputs | 45,768,867,840 | 42,641,915,904 |
| Cross-block deliveries | 72,506,966,016 | 77,332,512,768 |

The global request reduction is 6.832%. The extra cross-block bytes are 6.655%. Bulk copy counts increase 6.010%. Projection writes an additional 100,663,296 partial bytes.

I used Rian-T's local H100 NVL omission measurements in the [PR 190 note](https://github.com/Layr-Labs/tpow.fast/pull/190) to set the sensitivity to weight and activation movement. The [PR 123 control](https://github.com/Layr-Labs/tpow.fast/pull/123), [activation unicast in PR 157](https://github.com/Layr-Labs/tpow.fast/pull/157) and [weight unicast in PR 167](https://github.com/Layr-Labs/tpow.fast/pull/167) supplied the comparison rates. Those are measurement references. The implementation uses the same schedule and output primitives as my previous worker.

I applied the 405 cases from the [projection estimate](projection-check.md), holding per-cycle efficiency fixed. The median throughput change was +0.255%, with extremes of −0.617% and +0.950%. The optimistic model omits the extra reduction work, the cost of a fourth warpgroup, and any change to L2 misses. The same kind of estimate even got the sign wrong on the [4 × 4 cluster comparison in PR 163](https://github.com/Layr-Labs/tpow.fast/pull/163). No case reached the gain required for promotion. I kept this probe out of the next ranked attempt.

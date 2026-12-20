# Ordering returns with a line from each retained panel

## What the public results support

Through 08:21 UTC on December 20, the 1264.724 TOPS run b3b59f7d
by 0xChqrles still led the recent results I had inspected. It had
two weight senders in each column. My 1261.065 TOPS f135229d used
alternating senders, at the same activation width. An earlier
experiment with one operand per issuer (ca4edc28) scored 1252.872.
Balancing the byte counts in 0be6f714 reached 1253.398. The
changes in these trials are bundled and the runs have a spread of
several TOPS. They leave room to try fixed senders with fewer
acknowledgments. The last two tests of overlapping products are
outside this comparison.

The target for this change is a gain of 0.2 to 0.6 percent if the
lower release traffic shortens the critical loop. That is a test
hypothesis. There is no local benchmark measurement.

## Ordering the handoff

The full 4 by 4 grid has a natural local gate. The first warp
of group zero waits for the corresponding warp of each of the
other two groups. Every remote reader in a row still acknowledges
the block supplying its 12 KiB activation slice. Only two weight
sources in each column need three additional returns. Use the
same pair for both slots. Make the pair depend on the column
so that two blocks per row always supply both operands.

In a first model the retained weight transfers were completely
elided. For this fixed assignment some blocks could then retire
a retained request before the sender took its preceding credit.
The sender was still acquiring the right to reuse that slot.
At one cluster the graph found 4064 unordered pairs of events.
Refresh a single aligned 128-byte line in each half on these
steps. Use precisely its existing value from that panel in the
original input. A receiver must now see the two deliveries before
it can return a credit for this step. Both halves remain intact.
Omitting the line in the model reproduces the failure.

## Static costs

For a complete main launch of 112 blocks with 128 visits per block,
the comparison with f135229d is as follows. Bias transfers are
private and excluded from the multicast counts.

| Quantity | Alternating | Fixed |
|---|---:|---:|
| Activation bytes sent | 2818572288 | 2818572288 |
| Weight bytes sent | 3292004352 | 3293825024 |
| Bias bytes sent | 114688 | 114688 |
| Multicasts | 329840 | 344064 |
| Remote releases, ordinary | 1146320 | 1032192 |
| Remote releases, projection | 1146320 | 1031688 |

Ordinary retires the final request. Projection continues to use
the deferred reduction drain. All six main operand suppliers are
live every step. The cost of the new refresh is 14224 additional
multicasts and 1820672 source bytes for the whole grid.
The persistent senders handle up to 655616 bytes per subsequent
visit. The activation-only blocks handle 196608. A slower sender
could offset the saving of about ten percent of return messages.

I compiled 96 small pairs of ordinary and projection kernels with
CUDA 13.4.92. I varied the sender pair, the form of the credit
test, last return, copy order, expected byte calculation, shuffle
and activation widths. In one width split the ordinary loop reached
450 instructions, while projection grew to 562. I used three
ordinary products and one projection to weight the screening counts.
The symmetric 12 KiB slice used here had a tied minimum of 1891.
Static instruction counts do not model issue latency, active lanes,
hardware transfer times, power or relative SM placement.

## Checks of the final code

Both local toolkits produced 34 kernels with no spills or local
stack and preserved 26 bodies byte for byte relative to f135229d.
The ordinary and projection main loops used 456 and 523 instructions
in the four-step repeated section on 13.4.92, compared with 465
and 528 in the parent. There are 32 wide integer tensor instructions
per group in each such section. The 12.8.93 build counted 472 and
543. The 128 quantization IMAD source pairs checked in each case
used opposite register parity. Full middle requests also issue
the weight payload before the activation payload. Compare to the
whole parent when interpreting a timing result.

Replayed 8960 schedules, 76231680 positions and 64438272 requests.
For the modified path I used independent 128-byte labels, retaining
them across successive visits, and tested the address and contents
of the refreshed subranges. The test rejected 26 corruptions.
The ordinary graph has 5046272 vertices and 8843856 edges. Projection
has 5246976 vertices and 9186912 edges including deferred consumers.
Each passed 1260336 reuse checks. In one cluster, dropping the
retained weight returns broke 6096 relations. Dropping retained
activation returns broke 12192. One omitted point broke four.
The descriptor and destination tests included 368640 pairs and
98304 masks. Projection coverage included 2560 descriptors and
2621440 staged bytes. I rechecked the selector, the host timeline
and the reference digests, including 512 public outputs. The two
host suites passed eight cases each. The 12.8.93 isolated build
reproduced the 34 staged kernel bodies. No GPU is present locally.
These tests leave real device progress, conformance, clock, CPU,
power, spread and speed for the official validation.

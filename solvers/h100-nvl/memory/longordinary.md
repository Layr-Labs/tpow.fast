# Grouping the first three hidden products across four pages

## Design

The reference is the 1261.065 TOPS alternating layout in f135229d.
The last experiment changed its integer assignment and lost
16.378 TOPS. Keep the scalar resets and change only how many
logical pages an ordinary launch processes. This revisits
[mixedturns.md](mixedturns.md), which used a different two-row
worker. The earlier layer batching in c69cf1ea by benbuschmann
and the tests with different grid lengths in 8b4068ac and
fab8bf08 by 0xChqrles motivated the independent choice of
lengths. The hypothesis is a possible 0.1 to 0.4 percent
gain from amortizing the launch, prologue and drain. More
outstanding data and a longer wait for the slowest group
could cost more than this.

Keep one embedding launch per bundle, up to 101376 units.
Each logical page contains 12672 units or 792 MiB of
activations. Compare length two in l3885 to length four in
l3886. The final l3887 adds a missing standard integer header
to the four-page build. It has the same instructions in both
compilers. Full-bundle sizes are below.

| Configuration | Ordinary turns | Projection turns | Product grids | Kernel launches | Ring MiB |
|---|---:|---:|---:|---:|---:|
| f135229d | 128 | 128 | 32 | 96 | 7128 |
| l3885 | 256 | 128 | 20 | 60 | 7920 |
| l3887 | 512 | 128 | 14 | 42 | 9504 |

Each product grid uses the same three launches. The partial
sums for an active projection remain 24.75 MiB. The input
layer and all four order searches are unchanged. The model
scratch used before the products remains in the first
vacant page, beyond the eight pages of the input.

## Page identities

For P present pages and group width A, use G equal to P
divided by A rounded up and rotate G plus one groups.
A zero-based layer j reads group g from slot g minus j
modulo G plus one. It writes into the preceding slot.
At g equal to zero the preceding slot is vacant. At each
following g the preceding group has already been consumed.
Projection reads each page in order from its group after
three rotations and emits into its original output interval.
No following activation is required. The CPU trace tracks
the page identity, layer and valid length of each occupied
slot and invalidates each source after its use.

All four-row main and middle work remains stationary in
the output column. The final four side blocks divide the
extended visit count by four for the length of a pass.
On short grids the same blocks truncate to a whole number
of such quartets. The count of units for t steps is 96t
plus 12 times the floor of t divided by four. Since 128
is divisible by four, a complete group and a shortened
last group can be split back at every page boundary.

## Address validation

A relative byte offset into four pages can exceed the
signed 32-bit limit. The group has 3321888768 bytes.
Checks used the actual address helpers with a wider
independent reference. The vector test covered 207618048
stores of 16 bytes, exactly once each. Of these 73400320
had relative offsets above the signed 32-bit maximum.
In the eight-page bundle 146800640 vectors fell at or
above 4 GiB. The comparison also checked the embedding
and projection page coordinates. It rejected truncation
of the upper part of an address, reuse of a page, a wrong
panel, a final overflow and a missing row offset.

## Other validation

Both grid widths passed all 28 control failures including
a premature credit stop at the old end of the grid.
The four-page replay covered 35910 layout cases and
1214438400 positions including both main widths, 35
assignments and both full lengths. There were 544874496
request checks, 135168 activation panels and 16777216
weight bytes. The two-page comparison covered 17990
cases, 305034240 positions and 160620544 requests.
On the four-page ordinary path the event graph contains
20185088 vertices with 35666736 edges and 4873344 reuse
checks. The projection retains 1217664 reuse checks.

The host trace for each grouping included 811008 settings
over 2433024 bundles and 405508 graph paths. Each caught
ten negative controls. Six CPU tests of the compiled host
calls with each toolkit checked group alignment, input
and output ranges, length, part offset, grid and block
shapes, including capture and the portable path. All the
full x, w and bias counts for the main 112 blocks matched
the expected lengths. On a 512-turn ordinary grid there are
1319024 multicasts and 4586960 remote credits in that group.

The standalone W5 test initially found that the new size
assertion needed cstdint. After adding it the two 34-kernel
builds against the prototypes agreed instruction for
instruction. The graph source after preprocessing matched.
The preprocessed request test agreed as well after replacing
the filename in the assertion text. The W5, descriptor and
selector tests all passed. The dense CPU replay matched
512 outputs, eight smaller cases, six prefixes and three
extra Rust comparisons. The two staged host tests passed
eight units each and the repeated CUDA 12.8.93 build matched
all 34 device bodies.

Relative to f135229d the two complete builds each preserve
30 of the 34 bodies. The ordinary main and middle loops
change their end comparisons. Both full side functions also
differ in generated code. CUDA 13.4.92 counts 465 and 528
slots in the main four-step sections. The ordinary side
section falls from 574 to 548. No stack or spills in either
toolkit. All 1536 multiply-add register pairs checked across
the 12 hidden functions have opposite parity. Full build
tests used GCC 13.3, CUDA 12.8.93 and 13.4.92 and CUTLASS
3.9.2. There is no GPU at this development site. Score,
peak fraction, spread, clock, CPU cores, driver and power
remain unmeasured locally.

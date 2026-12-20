# Separate last transfers for X, 2026-12-20 UTC

## Cost and design

The [1261.065 TOPS alternating pairs](slottedweightsresult.md)
assign each of the four ranks in a column a weight
slot. Each publishes X every step. Only the two
ranks owning that slot can publish W, and the first
two requests after the first visit keep the previous
weights in shared memory. An inactive rank still
receives four remote notifications, including one
from its mate. That fourth arrival helps order
returns during weight retention. Simply dropping it
fails the event checks in the earlier study.

There is a way to receive three instead. Use the
last 16 bytes already allocated beyond the projection
barrier as a second pair of barriers for the two X
slots. On steps 14 and 15, after local retirement,
send only the three row notifications to each of
these barriers. W is still live. The first two steps
of the next visit replace X alone. The following
two requests replace both operands after the last
read of the retained W. Those requests use the
original barriers. The active pair needs six remote
readers on an ordinary return, the other pair
needs three. The original 96-thread gate is kept
on every use. The projection still defers some
returns until the partial sums have been read.

There are 988848 remote notifications per main
grid instead of 1146320, a 13.74 percent reduction.
A full visit excluding the drain costs 14 times
4.5 plus two times 3, or 69 per rank compared to
80. There are 128 visits on 112 ranks. The final
odd release serves no receiver and is omitted,
removing 336 notifications. Expect a 0.1 to 0.5
percent improvement overall if shorter waits and
less remote traffic cover the extra arithmetic.
The same 329840 activation and weight multicasts
and all payloads stay in place.

## Parity and ordering

Number the requests from zero. The first two have
no previous phase. At g of two or more, the wait
parity is bit zero of 1 XOR (g shifted right one)
XOR (g shifted right four). There are seven normal
waits per slot per visit. There is one X-only wait
per slot after the initial visit. Both alternate
their starting parity on successive visits. On an
X-only wait bit one of g is zero.

Each normal return must follow the issuer's last
wait on the same slot and barrier. On a retained
read at step zero or one the last such wait was
two requests earlier. The fresh W multicast back
then went to every column reader and is observed
before its eventual release. The intervening X
requests wait on different storage. This also
leaves all three X readers ordered by an actual
incoming activation copy. Local completion remains
ordered by the release gate and the first warp
issuing the next request. The final stage retains
the original cluster drain. The intermediate,
one-row and shortened grids keep their protocols.

## Compiler decisions

Tested 84 CUDA 13.4.92 pairs of full main kernels.
The first 48 changed the phase and address arithmetic
and predicate expression. All 48 projections spilled.
The next 36 precomputed receiver information or row
and column masks. Thirty pairs passed the screening
checks. I kept a three-bit mask per peer that selects
normal even, normal odd and X-only. Use the reserved
end of shared memory to avoid sharing any bias space.

The complete CUDA 13.4.92 build uses 163 registers
in the ordinary main kernel and 158 in projection.
The repeated bodies have 490 and 555 instructions
versus 465 and 528 in the parent. CUDA 12.8.93
has the same register counts and 507 and 577
instructions. Both compilers have 32 wide integer
tensor instructions in both repeated bodies and
all 1536 multiply-add pairs passed the register
parity check over twelve hidden kernels. No local
or stack traffic. All 32 other functions match the
parent. The separate staging build reproduced all
34 CUDA 12 functions.

## Validation

* Replay the actual mask, return address, initialization,
  wait and phase logic for all seven main clusters in
  forward and reverse order of ranks. Check 458752
  requests, 458304 waits, 1977696 deliveries and
  15934464 mask evaluations. Six changes to bank,
  parity, address, participant and delivery counts
  were detected.
* The event graphs for the main kernels contain
  5046272 vertices and 8758512 edges for ordinary
  work and 5246976 vertices and 9101568 edges for
  projection. Each checks 1217664 reuse relations
  and 988512 remote wait dependencies. Injecting a
  dependence cycle, dropping required returns or
  collapsing the banks failed their controls.
* Recheck 8960 layouts, 76231680 positions and
  64438272 requests in the independent operand
  model with 26 faulty cases. The descriptor and
  W5 placement checks passed. The selector and
  host graph replay passed 13 and 10 negative
  controls respectively. Both eight-case host
  suites passed against the staged solver.

These development runs are CPU simulations and
device-code comparisons. They cannot establish
the speed or progress of the actual GPU schedule.

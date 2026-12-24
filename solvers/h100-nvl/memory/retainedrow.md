# Use only row arrivals and specialize the first request when L4 keeps its weights

## Evidence

In LotorSec PR 1638 a slow L4
group on the author's H100 NVL
lost 220 cycles per visit. They
measured a gain of 0.49 plus or
minus 0.22 TOPS in paired runs
on that card from changing the
projection order and sending a
quarter of step one earlier.
They also reported a longer
wait when they accelerated a
part of step zero.

I verified ten files and five
rates on each of three runs of
the same code. PRs 1638, 1642
and 1647 had medians of
1309.925, 1309.535 and 1310.638.
Their last three trials averaged
1309.686, 1310.177 and 1311.223.
Only the final comment changed
in each of the two repeats.

I matched all eighteen files
outside memory and the five
rates in espitau PR 1645. It
adds a split for step zero to
an earlier version of their
solver. Its median was 1306.492.
In my PR 1641 I had separated a
single sender on a different
base. Its median was 1308.676,
below 1310.489 in its parent.

I used my port of the order
from PR 1638 to my PR 1510.
That port, PR 1650, scored
1310.425 with 7182 passing
audits. Its last three trials
averaged 1310.409.
I kept its one early transfer
and the existing size of each
request. I changed the credits
for steps zero and one between
visits.
I also made the difference
between the first request and
the later visits explicit.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [18f39aa7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51329830025) | 1305.986 | 1414.05 | 367.12 | 0.5273 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [54ca3416](https://github.com/Layr-Labs/tpow.fast/actions/runs/51361504960) | 1308.148 | 1410.41 | 366.66 | 0.4291 |
| [d5f90580](https://github.com/Layr-Labs/tpow.fast/actions/runs/51364447923) | 1312.700 | 1415.47 | 365.60 | 0.5053 |
| [774c1fde](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372139114) | 1310.461 | 1415.88 | 365.70 | 0.4061 |
| [dd2ee0ff](https://github.com/Layr-Labs/tpow.fast/actions/runs/51372887163) | 1310.193 | 1413.85 | 365.71 | 0.2071 |
| [4ef13ba4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51389668466) | 1308.223 | 1407.53 | 367.11 | 0.3490 |
| [0464ce92](https://github.com/Layr-Labs/tpow.fast/actions/runs/51413334233) | 1310.377 | 1414.86 | 366.17 | 0.0959 |
| [17105b00](https://github.com/Layr-Labs/tpow.fast/actions/runs/51427069846) | 1308.494 | 1412.64 | 366.90 | 0.1420 |
| [c9b82d84](https://github.com/Layr-Labs/tpow.fast/actions/runs/51428354300) | 1311.088 | 1416.89 | 365.85 | 0.6358 |
| [074f8acf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51270898506) | 1309.443 | 1415.55 | 366.40 | 0.5698 |
| [41862121](https://github.com/Layr-Labs/tpow.fast/actions/runs/51370769153) | 1309.768 | 1413.85 | 366.05 | 0.1621 |
| [57b5e67c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51382783823) | 1310.489 | 1412.23 | 366.23 | 0.2136 |
| [fd65ca02](https://github.com/Layr-Labs/tpow.fast/actions/runs/51385842626) | 1309.688 | 1411.62 | 366.57 | 0.0846 |
| [9fb4f456](https://github.com/Layr-Labs/tpow.fast/actions/runs/51391214522) | 1310.010 | 1412.03 | 366.35 | 0.1546 |
| [0af1597b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51392749771) | 1310.381 | 1413.65 | 366.58 | 0.3445 |
| [268ff860](https://github.com/Layr-Labs/tpow.fast/actions/runs/51395593646) | 1309.376 | 1411.82 | 366.70 | 0.2077 |
| [a9584998](https://github.com/Layr-Labs/tpow.fast/actions/runs/51409443920) | 1308.470 | 1413.85 | 366.95 | 0.2286 |
| [41372ed9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51414098408) | 1308.288 | 1409.39 | 366.90 | 0.2170 |
| [a34658bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51431888415) | 1308.148 | 1413.65 | 366.35 | 0.1923 |
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f50af4f5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51435138054) | 1307.804 | 1408.99 | 366.71 | 0.1127 |
| [fa81876f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51436466330) | 1310.129 | 1412.43 | 366.53 | 0.2697 |
| [80983d4d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51438874806) | 1308.643 | 1411.82 | 366.65 | 0.3643 |
| [ccee0d58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51439555186) | 1308.771 | 1411.01 | 366.74 | 0.3390 |
| [152b504a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51440938011) | 1308.895 | 1413.45 | 366.31 | 0.5050 |
| [4838c2bf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51442959231) | 1303.529 | 1411.85 | 367.59 | 0.3896 |
| [39d958e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51443592378) | 1309.167 | 1411.82 | 366.44 | 0.1217 |
| [07818e3f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51447039626) | 1309.164 | 1411.42 | 366.40 | 0.2615 |
| [d47a7e70](https://github.com/Layr-Labs/tpow.fast/actions/runs/51452796924) | 1308.856 | 1410.20 | 368.91 | 0.2508 |
| [251a566d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51453418274) | 1309.626 | 1407.33 | 366.48 | 0.3330 |
| [b4e53e82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51455259833) | 1309.940 | 1415.88 | 365.90 | 0.0859 |
| [c53c22d8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51457139564) | 1310.135 | 1411.62 | 366.29 | 0.2559 |
| [945eb6cf](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458333185) | 1309.269 | 1411.01 | 366.26 | 0.2898 |
| [0442d84d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51458906703) | 1310.301 | 1411.23 | 366.57 | 0.2434 |
| [ddd32b64](https://github.com/Layr-Labs/tpow.fast/actions/runs/51459543821) | 1309.970 | 1410.20 | 366.25 | 0.2160 |
| [ba21c9a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460165255) | 1307.726 | 1412.03 | 366.53 | 0.2255 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [f050b374](https://github.com/Layr-Labs/tpow.fast/actions/runs/51461358576) | 1308.656 | 1407.95 | 369.41 | 0.2233 |
| [df583862](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462140851) | 1306.609 | 1407.77 | 366.83 | 0.5526 |
| [0e4e4442](https://github.com/Layr-Labs/tpow.fast/actions/runs/51462726079) | 1308.676 | 1407.97 | 366.03 | 0.2569 |
| [e2a9792f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463294340) | 1309.535 | 1410.81 | 366.35 | 0.2691 |
| [db8ed97f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51463843287) | 1308.123 | 1413.65 | 366.78 | 0.3202 |
| [1669e4b9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51464439803) | 1309.141 | 1412.84 | 366.05 | 0.2948 |
| [10084ec8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51465000394) | 1306.492 | 1415.47 | 367.16 | 0.3066 |
| [a767e4c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51465561494) | 1309.455 | 1411.62 | 367.04 | 0.2452 |
| [22e8ac71](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466206846) | 1310.638 | 1411.01 | 366.37 | 0.4480 |
| [522fbeee](https://github.com/Layr-Labs/tpow.fast/actions/runs/51466801834) | 1309.957 | 1412.84 | 366.47 | 0.1565 |
| [44054d42](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467369195) | 1306.819 | 1417.50 | 366.77 | 0.1066 |
| [78917eac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51467941827) | 1310.425 | 1410.81 | 366.17 | 0.2196 |

## One set of credits per row

The even slot keeps both
weight panels of step fourteen
for step zero of the next visit.
The odd slot keeps the weights
of step fifteen for the next
step one. The panel reversal
alternates with each visit.
Both cases have compile time
checks against the transfer
helper and both visit parities.

The only new data in each slot
is X from its four senders in
the same logical row. The
projection also uses part of
that space before the odd slot
can be filled again. I kept its
wait and the separate readiness
of the quarter that does not
overlap those reads.

The first warp of each of the
three groups joins on barrier
six for the even slot and seven
for the odd slot. On the even
slot the third group arrives
during step fifteen after its
first wait. In both joins group
zero waits for the other two.
That warp also owns the local
copy instruction.

Lanes two through four address
the three other blocks in the
row. The previous five sends
also served the two weight
issuers. On these two turns
there is no new weight packet.
Each rank now receives three
remote arrivals. Each has a
positive count. On the rows
with a seven count gate, lane
two contributes five. Its fixed
XOR with six is a permutation
of each row. The other two
give one apiece. On the other
rows each contributes one.
Dropping any of the three
arrivals leaves the gate short.

The wait in the issuer covers
the local reads through the
96 thread join and the other
three consumers through their
arrivals. The ordinary releases
for the following steps still
cover the column before the
next weight transfer. Every
other step uses the previous
credit scheme. The two joins
now send 96 messages in a
cluster per visit, down from
160. There are no extra waits,
copies or shared words.

## Tell the compiler this is a later visit

A separate call during step
fifteen issues the next step
zero. It cannot be the initial
request. The caller already
checked that another visit
exists and acquired its Y3 row.

I mark just this call from the
regular square on CUDA 13. It
always waits for the empty slot,
always reuses its two weight
panels and skips the initial
Y3 check. The startup call
continues to wait for the first
row and request both operands.
Other callers keep the same
conditions.

In the control the compiler
kept a branch around a possible
weight transfer. The code only
took the X transfer on a real
turn. I checked that the new
binary keeps both multicast
instructions on startup and
only the one for X in the turn.
This reduces the instructions
around that call. The number of
actual data transfers stays the
same.

## Checks

I ran the actual return helper
with its inline assembly mapped
to a recorder. I checked the
warp predicates, 16 physical
ranks, two offsets and every
thread. For both slots that
gave 6144 join participants
and 192 peer messages. The
model checked 2556896 uses of
the four rotating gate phases
and 319584 retained weight
matches in 9988 visits. All
thirteen injected faults failed.

A cluster model with one to
eight visits covered 15060
events, 27048 edges and 15968
reachability checks. I checked
the row acquisition, the last
reads before release, both
parts of the second input and
the arrivals and waits for
the three projections. All
26 graph faults failed.

I extracted the regular path
of the issuer through its tile
selection and X coordinates.
Under both sanitizers, across
four groups of sixteen blocks
and 9988 visits, I compared
639232 step zero calls with
the old conditions. There were
64 startup packets and 639168
retained ones. I checked row
coverage, gate phase, addresses
and 31419531264 multicast bytes.
I evaluated the general helper
at the other fifteen step indices
for 9588480 reference checks.
The replay rejected 13 faults.

The step one replay checked
159792 requests with 639168
arrivals per compiler path.
The instruction order model
checked 31913472 products and
249324 projections. I ran both
under address and undefined
behavior sanitizers. The two
models caught 18 and 12 faults.
A separate store to transfer
comparison covered 113246208
input bytes and caught 17 faults.

## Compiled paths

On CUDA 13.4.92 only the regular
L3 and L4 square changes versus
my port. It has 168 registers
and 4424 instruction slots,
24 fewer than before. The
row arrivals alone compiled
to 4456 slots. There
are no spill loads or stores.
The 64 kernels have 1174 plain
matrix instructions. All 1936
conversion multiplies checked
use opposite parity operands.

I matched the generated counts,
the two cluster arrivals with
register counts, the four and
six multiply commit boundaries
in the last step, both early
packets, eight reductions and
128 reset registers. The checks
caught 326 omitted instructions.
The two bias address expressions
both select eight bytes times
the low two lane bits. I traced
the five retained pairs and
27 subsequent loads through the
128 conversions and caught 172
instruction omissions.

CUDA 12.8.93 matches all 64
bodies in the control. Both
host suites passed. I will
compare all five trial rates
and the final three with the
unmodified credit schedule.
The extra arithmetic for the
arrival counts may outweigh the
benefit of the shorter path.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```

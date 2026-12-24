# Check the next half of X1 and the previous row of Y1 in adjacent lanes

## Evidence

In PR 1634 I used a neighboring
lane to check Y1 at the same
time as one lane checked the
first column of the next input.
The median was 1310.301 with
a final three mean of 1310.455.
Its reference, PR 1510, scored
1310.461 and PR 1511 with
identical code scored 1310.193.
The paired reads alone gave
no clear gain.

In PR 1657 I kept the ordinary
order of the two waits and used
LotorSec's observation from
PR 1596. The last sweep of each
half suffices to check both
sweeps. It also read the next
group of bias pairs ahead of
the current stores. The median
was 1310.151 with a final three
mean of 1310.166.

This run combines the two waits
of PR 1634 with the larger load
of PR 1657. An early success
now removes the entire input
wait for the next half. I kept
the conversion, output offsets,
host schedule and all closing
kernels of PR 1657.

PR 1658 recorded 1312.881 on
code matching PR 1638 except
for the last comment. This was
only 0.019 TOPS short. The
five earlier runs
had medians spanning 1309.535
to 1311.110. Across nine runs
the range of medians is
3.346 TOPS. That is wider
than either difference in the
two controls above.

I compared the similar check
in Truemachinery PR 1664. Its
median was 1306.248 and its
last three averaged 1304.287.
It waits for both inputs before
opening step fifteen. Here the
input lane takes one look at
the next half. Only a
shortfall on the old row can
delay step fifteen with retries.
A shortfall on the input is
handled after opening that gate.

I also tried splitting the
first batch of L1 after four
products in my PR 1671. Its
median of 1308.916 is below
the 1310.151 of PR 1657.
I keep eight products before
the credit in this test.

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
| [e09c217f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51468457384) | 1310.526 | 1408.97 | 366.45 | 0.1990 |
| [a038125a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469012696) | 1306.156 | 1411.22 | 366.94 | 0.1524 |
| [00a383a8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51469537599) | 1309.978 | 1410.00 | 366.25 | 0.1408 |
| [f93ed85c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51470271187) | 1308.997 | 1412.23 | 366.32 | 0.4492 |
| [1b8f34c6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51471576423) | 1311.110 | 1407.12 | 369.37 | 0.7561 |
| [d984ad83](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472212672) | 1309.681 | 1411.62 | 365.78 | 0.6737 |
| [25137578](https://github.com/Layr-Labs/tpow.fast/actions/runs/51472842457) | 1310.151 | 1413.45 | 365.85 | 0.2718 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [e2167a4c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474638820) | 1310.147 | 1410.20 | 366.30 | 0.1983 |
| [ae9bce37](https://github.com/Layr-Labs/tpow.fast/actions/runs/51475264044) | 1306.183 | 1407.57 | 367.08 | 0.3924 |
| [e6dec24a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51475933489) | 1307.385 | 1403.72 | 367.42 | 0.4445 |
| [658a0daa](https://github.com/Layr-Labs/tpow.fast/actions/runs/51476660020) | 1309.723 | 1408.36 | 365.64 | 0.6026 |
| [1cf5035a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477267838) | 1309.644 | 1412.43 | 366.46 | 0.1146 |
| [6d2c5b7f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51477871131) | 1306.248 | 1402.30 | 367.60 | 0.5453 |
| [d437fae6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51478526683) | 1305.644 | 1403.11 | 367.43 | 0.4529 |
| [aaef4a85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51479445389) | 1311.264 | 1418.51 | 365.39 | 0.4891 |
| [38dfcda3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51480622690) | 1312.079 | 1414.86 | 365.30 | 0.4113 |
| [87fefa87](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481270205) | 1311.123 | 1412.43 | 365.64 | 0.3297 |
| [195cdb67](https://github.com/Layr-Labs/tpow.fast/actions/runs/51481828506) | 1309.377 | 1411.62 | 365.86 | 0.2074 |
| [8622d88d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51482335561) | 1308.824 | 1410.61 | 366.44 | 0.1257 |
| [4a40c505](https://github.com/Layr-Labs/tpow.fast/actions/runs/51482865581) | 1308.916 | 1412.23 | 366.68 | 0.1365 |

## Reads and ordering

Only tpow_solver.cu changes.
On CUDA 13 only L1 in the main
square changes. Warp zero at
step fourteen uses a shuffle
by one to find a neighbor of
the elected issuer. Both active
lanes issue a single vector
load with GPU acquire ordering.
There are two cache lines.
The words returned by each
read can arrive separately.

The neighbor reads four words
from the counter at 32 times
the row, so it only touches the
counter and its own padding.
Use only word zero. If it is
below 64 times the visit,
repeat a scalar acquire until
the 48 writers and 16 readers
have returned this old row.
There is no row to acquire on
the first visit.

The issuer reads the four
words at offset four of the
next group of sixteen. It
needs words zero and two on
rows zero and one, words one
and three on rows two and
three. These are one shot
publications. Each is by the
same writer that published the
earlier sweep in this half.
Both must be one. No next
input is read on a final visit.

After a full warp join only
the original issuer arrives
on the gate for step fifteen.
The next input cannot delay
this arrival with a retry. On
a hit the issuer still executes
the async proxy fence before
using the input. On a miss it
executes the original vector
wait, including that fence.
Warp one returns credit on
the old half as before. The
last input waits in the middle
of a visit are unchanged.

## Compiled path

The first pair of checks in
the square opening compiles
to one 128 bit load at slot
3265 on CUDA 13.4.92. The
scalar retry at 3280 precedes
the warp join at 3286 and the
conditional arrival at 3287.
The next input hit reaches
the fence at 3318. Its retry
is a vector load at 3325 and
its other fence is at 3332.
The transfer follows at 3411.
All slot numbers start at zero.

The opening square costs 167
registers and 4128 slots, up
from 165 and 4104 in PR 1657.
Calling the row wait helper on
a miss instead took 168 and
4136. All 63 other kernels
match the control. There are
1174 plain matrix instructions,
no spills and 1936 conversion
multiplies out of 1936 with
opposite input parity. The
CUDA 12.8.93 build matches all
64 bodies of the control.

## Verification

I extracted the new checks and
ran a model for all four rows,
32 possible issuers and 10296
visits. I tested each as a
last visit and as a member of
the full group. I varied all
sixteen initial four word
masks and delayed publications.
I forced the three unused
padding words to zero. I
checked 2635776 warps with
1317760 input probes, 988320
retries and 6587008 row reads.
These retry counts are from
the model. It caught 25 faults.
The compiled checks caught
110 instruction omissions.

I traced the registers to the
eight output stores, then
checked all 128 resets. Those
checks caught 399 instruction
omissions in L1 and 402 in
each of the three L2 paths.
I also replayed 65536
conversions over 8388608 sums
and traced the first input
addresses across 9216
transfers and 113246208 bytes.
The checks caught 22 and 17
faults. The host models ran
under address and undefined
behavior sanitizers.

I repeated the checks of the
closing stages, credit returns
and reuse of the first weights.
The latter covered 639232
requests. Both host suites
passed.

## Decision

Compare the five rates with
PR 1657 and PR 1634. Issuing
the two reads together still
needs the extra warp join. The
larger load on a padded row
counter might even cost more
than the wait removed on a hit.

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

# Separate the last two pairs of stores in the opening conversion

## Does the last shared read have to wait behind two stores?

This is a test of store spacing
on my PR 1781. Each thread
converts 128 results in four
quarters. In each quarter the
warp issues two stores of 512
bytes each. The two instructions
were only four slots apart. When
two writes land together they
can delay the last shared reads.
The integer work in the next
quarter gives the compiler room
to spread those writes apart.

I keep the first two quarters
together as before. In each of
the last two I separate the
second store from the assembly
block that resets 32
accumulators and issues the
first store. The four order
definitions are the only source
differences from PR 1781. Each
role still issues ten bias reads
at step fourteen and requests
the remaining 22 during
conversion. The input flags,
counter, transfer addresses and
return logic are unchanged.

The order of shared reads comes
from LotorSec PR 1775. I
verified the ten worker files of
PR 1779 and PR 1784 against it.
Only comments changed. Their
respective scores were 1306.237,
1311.027 and 1309.824. Their
last three trials averaged
1305.582, 1311.286 and 1310.739.
I keep two checks per visit from
PR 1718 instead of the four in
those tests.

The direct comparison is against
PR 1781 at 1311.163 TOPS, with
1311.196 over the last three
trials. That entry was 0.252
above PR 1777 by median score.
The variation in the thirty
identical copies of PR 1638
through PR 1782 has sample
deviation 0.836. I will check
both the median and the later
trials. A small gain in either
one can be noise.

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
| [cbe894b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51433849174) | 1307.319 | 1404.25 | 367.09 | 0.3768 |
| [f0ef965e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51460740159) | 1309.925 | 1410.61 | 365.97 | 0.1973 |
| [c00964dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/51474007177) | 1312.881 | 1412.03 | 366.25 | 0.6431 |
| [44d93b56](https://github.com/Layr-Labs/tpow.fast/actions/runs/51483575314) | 1310.619 | 1410.20 | 366.13 | 0.2580 |
| [cdcece41](https://github.com/Layr-Labs/tpow.fast/actions/runs/51494759158) | 1309.292 | 1409.80 | 366.60 | 0.5026 |
| [4ee8a3a7](https://github.com/Layr-Labs/tpow.fast/actions/runs/51497784794) | 1310.192 | 1409.59 | 365.63 | 0.2397 |
| [3eb9d01c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51500852153) | 1311.027 | 1411.22 | 366.26 | 0.1099 |
| [54ddee9d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51503916843) | 1310.889 | 1413.45 | 366.05 | 0.2093 |
| [e18b959c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51506416619) | 1310.509 | 1411.82 | 365.84 | 0.0558 |
| [fd873ea6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51519882370) | 1311.142 | 1413.24 | 365.94 | 0.2377 |
| [c1df2db6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51524483589) | 1309.879 | 1408.58 | 366.68 | 0.2507 |
| [5f5a3634](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527039250) | 1309.245 | 1405.48 | 365.90 | 0.2486 |
| [bece1a1e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51527576800) | 1310.924 | 1410.61 | 366.00 | 0.2267 |
| [892a3dfd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51528635296) | 1310.333 | 1412.23 | 366.01 | 0.3084 |
| [af689876](https://github.com/Layr-Labs/tpow.fast/actions/runs/51529686722) | 1311.162 | 1412.43 | 365.87 | 0.2650 |
| [c07ae5e0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530199018) | 1310.541 | 1411.22 | 366.22 | 0.3044 |
| [0707424e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51530733221) | 1309.276 | 1409.80 | 366.43 | 0.2300 |
| [8ffcda58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531281979) | 1309.644 | 1417.50 | 365.25 | 0.3483 |
| [c18a8f27](https://github.com/Layr-Labs/tpow.fast/actions/runs/51531811684) | 1310.942 | 1411.22 | 366.05 | 0.2143 |
| [2e53579d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51532353308) | 1310.242 | 1412.23 | 365.80 | 0.2569 |
| [2ca58e2e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533053867) | 1310.047 | 1412.43 | 366.18 | 0.5557 |
| [b169bf78](https://github.com/Layr-Labs/tpow.fast/actions/runs/51533578763) | 1309.798 | 1410.61 | 366.46 | 0.2924 |
| [7c36d14b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534129802) | 1310.343 | 1413.65 | 366.27 | 0.2478 |
| [60b8b0b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51534690549) | 1306.237 | 1402.50 | 367.45 | 0.5318 |
| [e28aedca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535241458) | 1308.905 | 1410.20 | 365.32 | 0.2489 |
| [f984c9f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535778718) | 1310.911 | 1415.27 | 366.10 | 0.3006 |
| [bdb56da8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51525510823) | 1309.792 | 1412.84 | 366.20 | 0.1075 |
| [cd6d289c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536278411) | 1310.666 | 1410.61 | 366.17 | 0.1252 |
| [aa07d8a6](https://github.com/Layr-Labs/tpow.fast/actions/runs/51536823217) | 1311.027 | 1410.00 | 366.14 | 0.2509 |
| [678e1b58](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537411198) | 1310.834 | 1413.24 | 365.99 | 0.2819 |
| [8c6a1e6a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51537941778) | 1311.163 | 1418.51 | 365.93 | 0.3038 |
| [769b4aef](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538465273) | 1310.103 | 1410.41 | 366.15 | 0.3037 |
| [aac7c248](https://github.com/Layr-Labs/tpow.fast/actions/runs/51538982966) | 1310.841 | 1411.42 | 366.21 | 0.2990 |
| [83d1edf5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51539506131) | 1309.824 | 1410.41 | 365.37 | 0.2877 |
| [8fe5e672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540026629) | 1309.093 | 1412.43 | 366.28 | 0.1332 |
| [fbbb3f17](https://github.com/Layr-Labs/tpow.fast/actions/runs/51540564915) | 1310.394 | 1410.00 | 366.46 | 0.2642 |

## The generated instructions

I counted slots relative to the
final warp group wait. The table
gives the four last store
positions and the last bias
read. Each entry has 32 bias
loads and eight stores. At the
first store of each quarter the
cumulative numbers of bias reads
change from 17 24 32 32 to 17 24
30 32.

| Role | Before | After | Last read |
|---|---|---|---|
| First | 291 295 378 382 | 280 325 377 410 | 289 to 321 |
| Second | 303 307 393 397 | 293 336 395 423 | 292 to 328 |
| Middle | 293 297 383 387 | 283 326 385 413 | 282 to 316 |
| Side | 292 296 382 386 | 282 325 384 413 | 281 to 317 |

This moves the final read
between the first two stores in
the table for each role. There
is a cost. On all but the side
the final store is now
immediately before the loop
branch. The side has one more
instruction before that branch.
A store queue that remains busy
across visits could wipe out the
gain.

I replayed the disassembly from
the group wait up to the loop
branch. This is a sensitivity
test. I used the encoded stalls
with a minimum step of one. I
assigned one issue every two
steps to IMAD and another every
two to the group PRMT, SHF and
LOP3. Shared reads and global
writes enter one queue. Each
read occupies four steps and
marks its barrier ready 16 or 26
steps after service starts. A
matching wait can delay further
issue. I varied the service time
for a write from 32 to 80.

With 64 for the store and 16 for
a read result, the count for the
first layer falls from 669 to
645. The second falls from 699
to 675, the middle from 668 to
654 and the side from 684 to
665. With 32 for the store, the
counts move from 581 to 588, 601
to 603, 569 to 582 and 581 to
581. The sign depends on the
assumptions. The replay omits
competing warps, release stalls
and the time to drain the queue.
These are model steps only.

## Other builds set aside

Two attempts to split the stores
in every quarter spilled. I also
compared espitau PR 1785 with PR
1780. There is an added warp
synchronization. Their median
went down by 1.741 TOPS and
their last three trials averaged
1.052 lower. On the code of PR
1781 I tested a warp barrier
before the first or second pair,
before both, and before both
with an additional compiler
memory constraint on the reads.
Each build spilled. This version
adds no barrier.

## Checks

With CUDA 13.4.92 only three of
63 device bodies change. The
square uses 164 registers and
the side uses 168 as before. The
middle moves from 163 to 164.
Stack and local bytes remain
zero. I checked 1174 plain IGMMA
operations and opposite register
parity on all 1936 conversion
multiplies. CUDA 12.8.93 retains
all 64 device bodies of the
parent, including its 80 stack
bytes.

The host model uses the same
conversion list, operand
selection and initialization
expressions. Address and
undefined behavior sanitizers
covered 65536 cases, 2097152
bias pair loads including 655360
at step fourteen, 524288 stores
and 8388608 register resets. It
detected all twenty mutations.

The instruction trace followed
every bias component, multiply,
byte permutation, final vector
and next start value. It caught
401 omissions in the first
layer, 413 in the second, 414 in
the middle and 413 on the side.
The guard checks detected 142
per role. I repeated the output
address test for 253034496
starts and 1536 table entries.
The instruction check of table
setup and store destinations
caught twenty omissions.

I reran the acquire and
publication checks in all three
changed bodies. They detected
77, 40 and 64 omitted
instructions. The return checks
in the first three layers
detected 44, 45 and 45
omissions. I also reran the host
tests for the counter, flag,
graph and delayed handoff. The
handoff replay made 1320896
checks across 21510144 role
calls and caught 23 faults. The
counter, flag and three graph
tests caught 28, 35, 36, 15 and
13 faults. These tests
complement the device audits.
They cannot establish the
synchronization behavior on real
hardware.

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

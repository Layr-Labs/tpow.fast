# Initialize two Y1 pointers per warp in the L1 square of PR 1761

## Evidence and question

The ordinary L1 blocks each
write the same output layout on
every second visit. Can moving
the repeated address calculation
out of the loop reduce work
without losing more to the added
state?

I checked LotorSec PR 1693 and
its repeats PR 1699 and PR 1705.
The ten worker files match apart
from trailing comments. The
three scores average 1310.170
TOPS. That worker puts two
pointers in shared memory and
also changes how it reads the
input. Dadon PR 1745 scored
1311.142 with the pointer idea,
more early bias pairs and
changes to other layers. I
checked the ten source files,
official rates and the actual
changes in each.

I checked the ten sources in
akki-rock05 PR 1765. That worker
uses two Y1 bases after the
stage barriers with twelve early
bias pairs on the large roles.
It also adds two kinds of
channel assignment. It scored
1311.162. In its private
comparison against PR 1658 it
won three of six rounds. The
average advantage is 2.057 TOPS
across all six but only 0.208
across the last four. Those
tests combine changes.

I compared the 28 files outside
memory in espitau PRs 1763 and
1768. The changed solver file
replaces two offsets with one
and raises both square bias
prefixes from ten to eleven. The
second changed file adds tests.
The official score fell from
1310.333 to 1309.644. The means
of the final three were 1310.832
and 1310.438. Neither comparison
isolates the address
calculation. For context the 27
scores with the PR 1638 worker
through PR 1767 have a sample
deviation of 0.874.

My reference PR 1761 scored
1310.924 TOPS. PR 1771 changed
the relative placement of the
two matrices and the ring. It
scored 1310.047 with 1308.487
over its last three trials, down
0.877 and 1.964 from the
reference. I return to PR 1761.
PR 1770 altered only the
embedding panel pacing from PR
1765 and lost 0.920 on its
official score. I keep both the
producer timing and the original
order of the bias reads fixed
for this test.

I also compiled a variant with
one 32 bit offset per thread.
That used 164 registers and had
eleven bias loads before the
first store of L1, counting the
initial ten. The original L1 and
the new table have sixteen by
that point. The table keeps the
same 162 registers and the same
eight store positions relative
to the final wait. This
comparison favors the table for
an isolated test. Neither static
count proves a time saving.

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

## A pointer for each warp and phase

On the ordinary square in L1 the
row and output column stay
fixed. Only the visit parity
changes which part of the ring
receives this result. The first
24 threads build a table in
parallel. Thread t writes entry
t. The low bit selects the
parity and t divided by two
selects the warp. Every visit
reads entry twice the warp
number plus the parity. All 32
lanes of that warp request the
same eight bytes. No other warp
reads that entry. This trades an
additional shared load for less
integer work inside the loop.

The pointer contains the Y1
page, the column offset, the odd
row displacement and the start
of this warp. Each group of four
warps has a stride of 8192
bytes. Within the group the warp
contributes 16 rows of 64 bytes.
Removing those complete rows
preserves the two swizzle bits
since they depend only on row
bits one and two. The lane adds
its original vector displacement
within the warp. The stores use
the original pitches.

## Lifetime in shared memory

The first two 112 KiB stage
buffers end at offset 0x38000.
Six barrier words follow them.
Bias begins at 0x38040. The
square uses bank zero because M
is four and the supplemental
branch requires M equal to one.
The second bank exists in the
common layout. I use its first
192 bytes from 0x38440 through
0x384ff inclusive. The head
barrier begins at 0x38840. The
writes finish before the
existing cluster barrier and the
table is read only after it.
This adds neither a barrier nor
a shared allocation. The side
path still has both banks.

## Independent address check

I extracted the initialization,
shared size expressions and
address selection into C++ with
the address and undefined
behavior sanitizers. The host
model uses a byte copy for the
shared load. It calls the actual
layout functions and compares to
a separate formula for each
lane. I shuffled the order of
the 384 writers, checked each
pointer has exactly one
initialization and overwrote the
entire first bias bank before
simulating the loads. I checked
14804992 bytes outside the table
for changes.

For each of 64 row and column
combinations I simulated 10296
visits with every thread. The
1536 initialized pointers were
read a total of 253034496 times.
I checked the first vector of
each lane against the original
expression and the independent
formula. These vectors cover
4048551936 bytes counting
repeated visits. I checked the
common index per warp and use
count per entry. The test
rejected twelve faults including
wrong table slots, a missing
writer, corrupt words, wrong
visit parity and exchanged warps
or lanes. It does not simulate
simultaneous device execution.

## Native inspection

I compared both builds to their
direct starting point. CUDA
12.8.93 keeps all 64 device
bodies and its 80 stack bytes.
CUDA 13.4.92 matches 62 of 63.
Only the square opening changes.
Its register count remains 162
per thread with zero stack. The
static size rises from 3768 to
3776 instruction slots. In zero
based numbering the L1 loop goes
from slots 2260 through 3536 to
2294 through 3542. This removes
28 slots within the loop. Static
counts include conditional
paths. A shared dependency can
still make execution slower.

I checked the predicate on the
first 24 threads, the store at
2004 and the cluster arrival and
wait at 2057 and 2063. The bias
copy at 2457 targets only the
first bank. The pointer load at
2674 and the lane additions at
2675 and 2676 feed the eight 128
bit stores. Their byte offsets
relative to the result are 0,
512, 4096, 4608, 49152, 49664,
53248 and 53760. All 32 bias
loads cover the original offsets
in strides of 32 with the lane
selecting one of four pairs per
stride. The first ten still
precede the final wait.

The store and address test
rejected 20 instruction
omissions. The shared memory and
bias test rejected 46. I reran
the acquire and publication
checks for the square, middle
and side paths. They rejected
77, 40 and 64 omissions. The
three checks on returning the
first input stage and issuing
its replacement rejected 44, 45
and 45 omissions. I counted 1174
plain IGMMA operations and 1936
conversion multiplies with
opposite register parity on
their two inputs. These tests
are checks on the compiled code.
The official service must still
verify the complete solver.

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

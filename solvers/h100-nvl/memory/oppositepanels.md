# Reverse the input panel order for the second group of 128 writers

## Which stores meet

In the input kernel each of the
two computing groups has four
warps. One group computes the
top 64 rows and the second
computes the bottom 64. In each
of four sweeps the groups make
two panels of 256 columns
apiece. The results go into the
ring the first layer reads. In
the baseline both groups within
the block go to the same panel
first. Some of these stores can
arrive together in the same part
of the ring.

I compared the 64 ns delay after
each panel in the work of Rian-T
in PR 1756 against PR 1658.
Their private difference was
0.050 percent in favor of the
delay. The official score of PR
1756 was 1309.792. The 29
official runs of the unchanged
PR 1638 worker including PR 1658
have a mean score of 1310.214
and sample deviation of 0.851.
PR 1770 of akki-rock05 tried the
delay in a different worker and
scored 1310.242. I want to test
the distribution of the stores
with no extra delay in the input
kernel.

I keep the first four warps on
the original order of panels
zero and one and give the other
four warps panels one and zero.
Three tiles of 128 rows fill two
row groups of 192. In the first
row group the three blocks of 64
rows therefore use the forward,
reversed and forward orders. In
the second row group they use
the reversed, forward and
reversed orders. A pair of
adjacent panels still shares one
2 MiB page but occupies
different sectors within it. The
sector table, actual contents of
the ring and order of reads from
it stay fixed. Separating
simultaneous writes could also
make it take longer to fill the
first panel. I am testing which
effect is larger on the ranked
card.

I start from my PR 1781. The
earlier reads of the second
through fourth groups of bias
words came to 1311.163 TOPS, up
0.252 on PR 1777. The last three
trials averaged 1311.196, up
0.319. I keep those four
conversion orders for this
comparison. Among the ten source
files only the input kernel
header changes.

## Earlier reads in the opening

I also checked the new run of
the worker of PR 1775. PR 1779
adds a comment to one file and
leaves the other nine exactly as
before. Its score increased from
1306.237 to 1311.027. The mean
over the last three trials
increased by 5.704. The second
version even had a lower first
timed rate of 1308.848 compared
to 1311.481 on the initial run.
This much variation on identical
code complicates the comparison
of small changes.

I checked all 28 source files of
espitau PR 1780. That version of
the earlier bias reads also
enables the four quarter
conversion and changes the
register reset. It improved the
score of PR 1773 by 0.491 and
the mean of the last three
trials by 0.055. This does not
isolate a change in ordering.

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

## Panel order

The high bit of the two bit loop
index counts iterations. The low
bit comes from the thread number
divided by 128. Group zero sees
indices 0 and 2. Group one sees
1 and 3. Taking the low bit of
the exclusive or of the index
and half the index maps them to
0 and 1 for the first group and
1 and 0 for the second.

I use the panel number in three
places. It selects a step of
16384 bytes in the weight
descriptor, an offset of 256
words in the bias cache and an
entry in the sector table. The
sweep still runs the other way
on the odd turns. Each group
visits each panel exactly once.
Within a panel the two matrix
products and the byte
conversions are the same as
before.

The first visit in the loop uses
an index below two for both
groups. That is when both groups
reach the existing credit check
where the output needs it. Index
zero alone would skip half the
block. The test stays after the
two multiplies have issued and
before the first output store.
The existing block rendezvous of
256 threads still precedes
publication of the final row of
each sweep and return of the
input. The original stepping
applies to every path outside
the online four sweep input
layout.

## Compiler checks

I tried four versions on an
earlier worker including
stepping the weight and bias
pointers backward for the second
writer and indexing them with a
separate reversal bit. Each
generated four bytes of spill
stores and four of spill loads.
An intermediate build that
recomputed the two pointers from
the panel index also changed the
standalone kernel and two bodies
on the earlier compiler. I
restored the original advancing
pointers for the ordinary path.

On CUDA 13.4.92, 62 of 63 kernel
bodies match the direct parent.
Only the combined front side
kernel changes. It still uses
168 registers and has no stack
frame or local bytes. There are
8240 instruction slots in place
of 8232 including alignment. The
loop used to run from slot 492
to 792 inclusive. Its new
positions are 495 through 800.
The last multiply of a panel
moves from 513 to 520. Its wait
moves from 529 to 537. The eight
stores now follow the wait by
78, 80, 137, 248, 255, 258, 261
and 262 slots. The branch at 800
comes after all eight. These
positions describe the static
instruction order. They do not
predict the elapsed cycles.

I checked all 1174 plain IGMMA
operations and the two register
parities on all 1936 conversion
multiplies. CUDA 12.8.93 matches
the reference in all 64 bodies
and in the staged build,
retaining the original 80 stack
bytes.

## Host model

I extracted the panel loop,
weight and bias addressing,
output map, input map and
transfer order from the sources.
The model uses a separate row
and column reference. It marks
every vector written in a shadow
copy of the input ring, rejects
a second store to an occupied
slot and consumes every marked
vector using the actual transfer
shape. I used the address and
undefined behavior sanitizers.

The page test checked 196608
sector choices across 256
placements. I exercised six
placements in full, each for six
visits, both parities, four
blocks per sweep and all 256
writer threads. I checked 884736
per-thread panel visits and
56623104 bias words. All 9216
transfers matched across
113246208 bytes. The test caught
all 38 injected errors including
skipped credits, swapped panels,
shifted weight or bias addresses
and an incomplete traversal.

## Instruction tests

I separately checked the new
index construction in the
machine code. I followed the two
descriptors, the output lookup,
the conditional credit check
with both loads, the loop
condition and the barrier before
the publication. I traced the
sixteen shared reads of four
words through all 128 multiplies
and 96 permutations to the eight
stores. For every word in each
store the source tuple includes
the proper four accumulator
positions. The test rejected 300
instruction omissions.

I repeated the compiled counter
and flag tests. They caught 77
omissions on the square, 40 on
the middle and 64 on the side.
The three host graph checks
rejected 13, 15 and 36 faults.
The flag test examined 52862976
cases and the counter test
53008956 pairs of entry
positions. They detected 35 and
28 errors. A delayed handoff
replay made 1320896 checks in
21510144 calls and detected 23
mutations. Only the official
audits exercise all of these
paths together on a device.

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

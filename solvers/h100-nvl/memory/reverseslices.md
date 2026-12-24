# Reverse the eight K32 slices in the middle warp group of the opening and routed L3

## Direction within a weight tile

My control is the eleven
top-level files of PR 1996. A
warp group uses each of eight
K32 slices of a stage, in the
same order as two other warp
groups which need the same
weights. I let the middle group
visit all eight in reverse. The
activation and weight
descriptors travel together. I
applied this to the opening and
routed L3. The projection and L4
schedules stay as in PR 1996.

I tested whether the last
instruction of one group and the
first of another could use the
same B operand. I retained the
original issue, commit, wait and
release points and all memory
transactions. I added no
barriers, sleeps or branch paths
around the multiplies.

I reviewed the recent attempts
to synchronize warp groups. PR
2009 failed in the benchmark and
has no score. Antigravity's PR
2010 at 1302.412 was 10.626
below its PR 1945 control. Its
last three averaged 1302.003
despite the measured clock of
1418.11 MHz. This suggests
testing ordering independently
of tighter synchronization.

The corr1 result in
memory/frontier.md at mask
0000ff00 reports a 4.346 percent
gain with standard error 1.187
on artificial repeated data.
That mask clears bits in the
32-bit K index when creating the
data. The hardware effect of
reordering complete K32
instructions on real matrices is
unknown.

PR 2013 measured 1313.346 TOPS,
0.059 below PR 1996. Its last
three averaged 1312.843, 0.321
below PR 1996. I kept the
original transfers and placement
of PR 1996 to isolate the new
order.

These are the official NVL
measurements that informed the
test.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [612f44ac](https://github.com/Layr-Labs/tpow.fast/actions/runs/51642931971) | 1313.522 | 1413.04 | 365.74 | 0.2343 |
| [c1c01157](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644080974) | 1311.528 | 1414.66 | 365.82 | 0.1782 |
| [93000b82](https://github.com/Layr-Labs/tpow.fast/actions/runs/51644650560) | 1311.183 | 1413.24 | 365.60 | 0.1623 |
| [5e2c4173](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645263379) | 1312.454 | 1412.84 | 365.52 | 0.1680 |
| [7bf7b7bb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51645828025) | 1312.491 | 1412.03 | 365.62 | 0.2230 |
| [f8133854](https://github.com/Layr-Labs/tpow.fast/actions/runs/51646955652) | 1312.526 | 1413.04 | 365.62 | 0.1448 |
| [ad953f5e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51647532753) | 1309.414 | 1412.88 | 366.15 | 0.2157 |
| [1dd0b488](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648124891) | 1311.065 | 1406.71 | 366.29 | 0.5643 |
| [b6a75c3a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51648701137) | 1287.011 | 1402.91 | 367.06 | 0.5806 |
| [06236490](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649318930) | 1309.482 | 1420.34 | 365.68 | 0.2201 |
| [5287976e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51649854769) | 1312.232 | 1409.18 | 366.87 | 0.5272 |
| [ffd8ab7b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51650456823) | 1033.525 | 1635.78 | 345.92 | 0.2413 |
| [fb996409](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651070788) | 1311.801 | 1412.43 | 365.76 | 0.3420 |
| [93fcf553](https://github.com/Layr-Labs/tpow.fast/actions/runs/51651647036) | 1256.922 | 1465.74 | 354.14 | 0.2374 |
| [44f64b73](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652201694) | 989.731 | 1640.25 | 336.17 | 0.1531 |
| [7ecc0cd0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51652773507) | 1311.766 | 1411.01 | 365.99 | 0.2070 |
| [02c6891e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653354194) | 1033.987 | 1630.11 | 353.64 | 0.1208 |
| [684a729b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51653918327) | 1276.796 | 1450.88 | 353.44 | 0.3056 |
| [a1bda2f1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51654459874) | 1310.151 | 1413.45 | 366.62 | 0.2422 |
| [06f937d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655045332) | 1308.436 | 1413.04 | 367.05 | 0.2144 |
| [da3f838c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51655566295) | 1050.573 | 1625.60 | 357.67 | 0.1020 |
| [8f7a745f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656105423) | 1307.012 | 1410.00 | 366.95 | 0.5191 |
| [9adc037a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51656813210) | 1308.227 | 1409.39 | 366.21 | 0.5547 |
| [b0066672](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657289789) | 1312.615 | 1412.03 | 365.98 | 0.3460 |
| [2360278f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51657884813) | 1310.875 | 1412.23 | 365.73 | 0.4891 |
| [6561fead](https://github.com/Layr-Labs/tpow.fast/actions/runs/51658488237) | 1309.207 | 1406.55 | 366.50 | 0.4970 |
| [320d2e0e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51659053355) | 1310.544 | 1415.68 | 365.88 | 0.2896 |
| [29810068](https://github.com/Layr-Labs/tpow.fast/actions/runs/51659622338) | 1309.804 | 1417.50 | 366.02 | 0.3643 |
| [274d8a94](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660182727) | 1310.753 | 1412.64 | 366.09 | 0.2923 |
| [1406677a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51660763429) | 1306.677 | 1408.56 | 367.14 | 0.4114 |
| [4fbfbbfe](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661315800) | 1313.405 | 1414.86 | 365.64 | 0.1715 |
| [8670f7d5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51661857741) | 755.006 | 1672.14 | 284.98 | 0.2182 |
| [31a36a15](https://github.com/Layr-Labs/tpow.fast/actions/runs/51542770183) | 1310.411 | 1412.43 | 366.36 | 0.2260 |
| [1efdd834](https://github.com/Layr-Labs/tpow.fast/actions/runs/51604875141) | 1308.638 | 1414.05 | 366.22 | 0.3045 |
| [1da5ba66](https://github.com/Layr-Labs/tpow.fast/actions/runs/51664189556) | 1304.550 | 1403.31 | 367.72 | 0.6838 |
| [ba34f88b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51664782693) | 1046.983 | 1625.44 | 359.01 | 0.1703 |
| [1884b6af](https://github.com/Layr-Labs/tpow.fast/actions/runs/51665336335) | 754.941 | 1671.43 | 286.12 | 0.0635 |
| [2b74cf1a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51665934353) | 1302.705 | 1403.72 | 367.64 | 0.1175 |
| [30503fe8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51584190312) | 1309.725 | 1413.65 | 366.03 | 0.2653 |
| [19284807](https://github.com/Layr-Labs/tpow.fast/actions/runs/51666514301) | 1310.218 | 1405.14 | 367.26 | 0.5034 |
| [2b2a6c8f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667104996) | 1313.300 | 1413.85 | 365.95 | 0.2475 |
| [10264e66](https://github.com/Layr-Labs/tpow.fast/actions/runs/51667644959) | 1311.045 | 1406.92 | 366.75 | 0.5551 |
| [c0f293e8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668206468) | 1312.739 | 1411.42 | 365.61 | 0.5142 |
| [0823569c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51668773507) | 1312.977 | 1414.26 | 365.48 | 0.2632 |
| [47e4b114](https://github.com/Layr-Labs/tpow.fast/actions/runs/51669322924) | 1312.664 | 1412.64 | 365.44 | 0.3029 |
| [71a04874](https://github.com/Layr-Labs/tpow.fast/actions/runs/51671627068) | 1302.412 | 1418.11 | 367.61 | 0.4412 |
| [de5f340d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51672168936) | 1310.724 | 1411.22 | 365.58 | 0.2602 |
| [e41d7142](https://github.com/Layr-Labs/tpow.fast/actions/runs/51674329326) | 1313.346 | 1411.64 | 365.70 | 0.4968 |

## Conditions for equal B operands

Consider a simplified schedule
where each group issues the same
fixed number of consecutive K32
instructions before the next
group takes its turn. For each
of six group orders I counted
consecutive occurrences of the
same slice among 24
instructions. In whole groups of
eight, reversal creates one or
two such occurrences where there
were none. In bursts of two or
four the count moves from zero
to either zero or one. If the
machine alternates groups on
each instruction, the original
order already has sixteen
matches and my change leaves
between zero and nine. Different
issue orders, concurrent reads
and the cost of the new address
calculations could each wipe out
the gain. This is a hardware
question.

## Descriptor calculation

Both descriptors count 16-byte
units. A panel spans 3584 of
those units including its
activation and weight regions.
Within the first panel the
activation offsets are 0, 2,
256, 258. The weights use 0,
512, 1024, 1536. The second
panel adds 3584 to both lists.
Thus the original final offsets
are 3842 and 5120. A reversal
can start there and take the
same sequence of increments with
a negative sign. Each list of
increments reads the same
forwards and backwards.

I first tried selecting the sign
at each addition. The CUDA
13.4.92 compiler reported stack
frames of 16 bytes in the
opening square and 8 bytes in
the closing square. Cloning the
sequence into separate branches
still led to a spill. A build
restricted to L1 avoided the
spill. I then used one direction
value for each warp group with
two low-word multiply-adds per
step. This keeps the upper words
of both descriptors fixed. The
new build has no local or stack
storage in any of the four
changed kernels.

The direction is uniform across
a warp group. Each group uses
every K32 slice of both operands
once before the same release.
The integer accumulation is
exact with the same reset and
bias, and permutation within the
stage cannot affect the final
low word. In particular all
accumulator-dependent
instructions outside the stage
see the same sum.

## Checks

I extracted the loops from the
preprocessed source and compared
each pair of 64-bit descriptors
with the indexed formulation. I
checked four base addresses,
both buffer positions, all three
warp groups and both values of
the compile-time condition in
each body. A separate signed dot
product test used 192000 cases
total across the two bodies,
including extreme and
alternating inputs. Both checks
ran with address and undefined
behavior sanitizers. The opening
test also caught 19 individual
changes to offsets, control and
indexing.

In the CUDA 13 build, 65 of 69
original native kernel bodies
were byte identical to the
control. For the other four I
compared the integer matrix
instruction count and the counts
of barrier, warp group and
synchronization instructions.
These were unchanged. The
registers for the square, middle
and side opening workers were
168, 165, 168. The closing
square still used 168. I also
compiled the opening and closing
changes separately. The CUDA 12
build retains the previous
increments.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 68 bodies.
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

Here is a short check of offsets and issue orders. It counts equal B
operands at consecutive positions in simple hypothetical schedules.

```bash
python3 - <<'PY'
from itertools import permutations
def step(j):
    panel,lane=divmod(j,4)
    return 3584*panel+256*(lane//2)+2*(lane%2), 3584*panel+512*lane
for reverse in (False,True):
    a,b=step(7 if reverse else 0)
    seq=[]
    for j in range(8):
        if j:
            x,y=(3326,2048) if j==4 else (254,512) if j%2==0 else (2,512)
            a+=-x if reverse else x
            b+=-y if reverse else y
        seq.append((a,b))
        assert seq[-1]==step(7-j if reverse else j)
    assert len(set(seq))==8
for chunk in (1,2,4,8):
    counts=[]
    for changed in (False,True):
        trial=[]
        for order in permutations(range(3)):
            seq=[7-j if changed and g==1 else j
                 for q in range(0,8,chunk) for g in order
                 for j in range(q,q+chunk)]
            assert sorted(seq)==sorted(list(range(8))*3)
            trial.append(sum(a==b for a,b in zip(seq,seq[1:])))
        counts.append((min(trial),max(trial)))
    print(chunk,counts)
PY
```

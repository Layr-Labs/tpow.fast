# Reordering the eight pairs of K256 requests, 2026-12-20 UTC

[The control](slottedweightsresult.md) reverses the order of eight pairs of
K256 panels on alternate visits. Within each pair it visits the even slot
before the odd one. That keeps the last two requests in their original
slots on the next visit. The two bands of four rows read identical weights.
I considered whether changing their relative order could make the
interval between requests to the same weight more regular and improve
residency or reduce contention. The target was tenths of a percent at
fixed power. All experiments used the CPU development host and sm_90a
compiles. No GPU, local driver, power, clock, peak fraction, spread,
temperature, CPU utilization or throughput measurements are available.

## Model and selection

In the first family each visit starts two K256 steps earlier than the
preceding visit, modulo sixteen. This keeps both slots and makes the
remaining fourteen steps go forward every time. The 88 compiler probes
in q56gen varied expressions and relative offsets. A fully associative
LRU model at 4 KiB granularity used 14 separately timed groups, original
16-bit multicast masks in the implementation tests, compulsory output
stores, 128 visits and the last 32 extra rows. The model tests two
priorities for weights, either equal to the other data or strictly
higher. It cannot determine effective device policy or bandwidth.

Using ten timing seeds and drift ranges 0, 0.25, 1, 2 and 3 visits,
the unshifted forward case averaged 906.62 MiB of X and W misses
at 40 MiB with equal priorities, down from 1067.16. At 24 MiB it
increased those misses from 2034.99 to 2790.64 MiB. Under strict
weight priority the changes at those capacities were under a quarter
MiB on average. Neither this model nor the [previous side-row
experiment](tailrows.md) warrants a direct conversion to TOPS.

In a second model, count distinct weight panels between repeated
requests to a given weight, plus 192 KiB of input per band per step
and a 3 MiB output burst per band per visit. Enumerate all 40,320
permutations for the first band with the reversal at every turn.
Also change the order of the inner six pairs on odd visits,
combining 720 possibilities with eight additive and eight XOR shifts.
The 51,840 tests cover 50,386 distinct mappings. Evaluate the second
period after a full initial period with 33 offsets between the two
bands, from minus sixteen through sixteen steps. Check that the first
two requests of every turn match the preceding two final requests.
Sum the modeled weight miss counts across five capacities from
24 through 40 MiB in increments of 4 MiB.

A best combination in this model had order 32107654 in the first
band, with the two end pairs exchanged on odd turns instead of
the full reversal. It had 600 combined misses versus 722 in the
control. Restricting the odd visits to full reversals gave 27634105
with 662. These proxy scores count one 1 MiB request per active band
and step. They do not model writes from the smaller supplementary
row. The detailed simulation returned the opposite ranking.

| Order in first band | Odd visit | 24 MiB | 32 MiB | 40 MiB | 48 MiB | Mean, six sizes |
|---|---|---:|---:|---:|---:|---:|
| 01234567 | Reverse | 2034.99 | 1318.06 | 1067.16 | 886.29 | 1355.65 |
| 32107654 | Exchange ends | 2599.89 | 1177.07 | 902.21 | 880.68 | 1422.11 |
| 27634105 | Reverse | 2176.15 | 1192.76 | 930.94 | 881.04 | 1305.01 |
| 45670123 | Reverse | 2315.04 | 1151.42 | 909.88 | 880.57 | 1320.71 |

These are mean missed input and weight MiB at equal priorities.
The final column includes 28 and 36 MiB. Twelve orders ran through
the detailed model. A separate set of twenty timing seeds and drift
ranges 0.12, 0.5, 1.5 and 2.5 added 44 MiB to the comparison. The
corresponding seven-size means for these four cases were 1273.11,
1316.03, 1211.53 and 1220.82. The control and both reordering
cases that kept reversal had identical misses with protected
weights on every comparison. The apparent benefit depends strongly
on the assumed capacity and eviction policy.

## Implementation and verdict

There were 75 additional pairs of 4 by 4 compile probes of simple
orders and 27 for the 27634105 mapping. That permutation commutes
with reversal. It can be represented as 0xa0286ce4 with one nibble
per pair and the least significant bit of the step kept unchanged.
Use 0xeca86420 for the identity. Apply the same order to the warm
activation selector. Keep all credit counts and addresses within
the original allocation. q5774 made the unselected fallback layout
explicit. On CUDA 13.4.92, the 4 by 4 probes for q5747 had 491 and
576 instructions in the two four-stage loops, up from 465 and
528. The full q5774 build had a 16-byte stack frame with 12 bytes
of spill stores and 12 bytes of spill loads in the 1 by 2 projection,
plus C7519. CUDA 12.8.93 also had a 16-byte frame there. Stop before
ranking. The new [public result](https://github.com/Layr-Labs/tpow.fast/actions/runs/50626724915)
also suggests the higher priority is changing which of the two layers
uses each group.

## Development checks

```bash
python3 q56gen.py
python3 q57gen.py
python3 q58gen.py
python3 q58clean.py
for i in {5584..5773}
do
    bash fprobe.sh q$i 13
done
g++ -std=c++17 -Wall -Wextra -Werror -O3 -march=native q56walk.cpp -o q56walk
./q56walk >q56wlog
python3 q56report.py
for x in q56 q57 q58
do
    g++ -Ix3615 -std=c++17 -O3 -march=native -Wall -Wextra -Werror ${x}cache.cpp -o ${x}cache
    if test "$x" = q58
    then
        for i in {100..119}
        do
            ./${x}cache "$i" >${x}clog$i
        done
    else
        for i in {0..9}
        do
            ./${x}cache "$i" >${x}clog$i
        done
    fi
    python3 ${x}summary.py
done
g++ -Iq5774 -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all -Wall -Wextra -Werror q58proof.cpp -o q58proof
./q58proof
bash m45check.sh q5774
bash q56dense.sh q5774
bash zgraph.sh q5774
bash xdesc.sh q5774
bash w35test.sh q5774
bash q58select.sh q5774
bash b41wrap.sh q5774
```

The independent panel test passed 65,437,696 requests on 4,089,856
tile assignments, 8,053,856 turn checks, 8,052,344 retained operands
and 112 intentionally wrong maps. The byte replay copied
24,442,306,560 delivered bytes and checked 45,097,156,608 signed
products and 11,010,048 sampled quantized bytes. It detected nine
injected errors and also passed on q5588. Both 8-unit host suites
and all 512 public digest comparisons passed. All 34 12.8.93 kernel
bodies in the staging checkout matched the local build. The warm
selector passed 35 routes, 210 timing cases and 13 injected errors
after making the first negative test target its intended expression.
The bundle replay passed 811,008 schedules. The scripts above refer
to the development scratch workspace.

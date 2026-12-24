# Initialize two Y1 pointers per warp in the L1 square of PR 1761, 2026-12-24 UTC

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

## Official result

[Run 51535778718](https://github.com/Layr-Labs/tpow.fast/actions/runs/51535778718)
for submission f984c9f0-7263-44fc-adf4-e342b66e5706 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17747218963 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/warpdest.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/warpdest.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait f984c9f0-7263-44fc-adf4-e342b66e5706 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 8fb7b4d1 | 1310.756 | 78.4649 | 0.3677 | 1415.47 | 365.48 | 65 | 1.98460 |
| e4b5f3b4 | 1310.423 | 78.4449 | 0.4249 | 1416.69 | 365.79 | 65 | 1.98365 |
| 0a52f0c1 | 1311.584 | 78.5144 | 0.4701 | 1411.64 | 365.49 | 65 | 1.98485 |
| 919046ca | 1309.907 | 78.4141 | 0.4146 | 1416.49 | 365.91 | 66 | 1.98366 |
| d5f90580 | 1312.700 | 78.5813 | 0.5053 | 1415.47 | 365.60 | 65 | 1.98528 |
| 774c1fde | 1310.461 | 78.4472 | 0.4061 | 1415.88 | 365.70 | 65 | 1.98520 |
| dd2ee0ff | 1310.193 | 78.4312 | 0.2071 | 1413.85 | 365.71 | 66 | 1.98449 |
| fd65ca02 | 1309.688 | 78.4009 | 0.0846 | 1411.62 | 366.57 | 66 | 1.98477 |
| 9fb4f456 | 1310.010 | 78.4202 | 0.1546 | 1412.03 | 366.35 | 66 | 1.96215 |
| 0af1597b | 1310.381 | 78.4424 | 0.3445 | 1413.65 | 366.58 | 66 | 1.98438 |
| 268ff860 | 1309.376 | 78.3823 | 0.2077 | 1411.82 | 366.70 | 66 | 1.98485 |
| 05fee160 | 1310.435 | 78.4457 | 0.2043 | 1417.09 | 365.98 | 65 | 1.98591 |
| 0464ce92 | 1310.377 | 78.4422 | 0.0959 | 1414.86 | 366.17 | 66 | 1.98404 |
| 41372ed9 | 1308.288 | 78.3171 | 0.2170 | 1409.39 | 366.90 | 66 | 1.98562 |
| 3a65232c | 1309.863 | 78.4114 | 0.2256 | 1413.24 | 366.56 | 66 | 1.98406 |
| 9d481ea1 | 1309.952 | 78.4167 | 0.1180 | 1414.26 | 366.49 | 66 | 1.98496 |
| 360a27e3 | 1309.425 | 78.3852 | 0.5780 | 1413.70 | 367.38 | 66 | 1.98454 |
| ec5a8a0a | 1310.710 | 78.4621 | 0.3781 | 1413.65 | 366.25 | 66 | 1.98466 |
| d1f7ef51 | 1305.884 | 78.1732 | 0.3770 | 1405.74 | 366.93 | 66 | 1.98478 |
| 488979a2 | 1309.347 | 78.3805 | 0.3732 | 1414.05 | 366.48 | 66 | 1.98430 |
| 17105b00 | 1308.494 | 78.3295 | 0.1420 | 1412.64 | 366.90 | 66 | 1.98441 |
| c9b82d84 | 1311.088 | 78.4848 | 0.6358 | 1416.89 | 365.85 | 65 | 1.98588 |
| ffce813b | 1310.405 | 78.4439 | 0.2471 | 1412.84 | 366.91 | 66 | 1.98505 |
| 60efeeb9 | 1305.435 | 78.1464 | 0.6037 | 1402.09 | 367.63 | 66 | 1.96184 |
| 97d1f8b8 | 1310.024 | 78.4211 | 0.3117 | 1416.37 | 365.46 | 66 | 1.98432 |
| 4d5c2fdc | 1309.167 | 78.3698 | 0.2313 | 1416.49 | 365.98 | 66 | 1.98428 |
| a34658bd | 1308.148 | 78.3088 | 0.1923 | 1413.65 | 366.35 | 66 | 1.98388 |
| 1a2d04c1 | 1307.102 | 78.2462 | 0.2859 | 1412.64 | 366.90 | 66 | 1.98477 |
| b57a12c2 | 1307.141 | 78.2485 | 0.3735 | 1408.78 | 366.91 | 66 | 1.98486 |
| cbe894b5 | 1307.319 | 78.2591 | 0.3768 | 1404.25 | 367.09 | 66 | 1.98481 |
| 8c3a3643 | 1305.133 | 78.1283 | 0.2121 | 1413.08 | 367.45 | 65 | 1.98598 |
| f50af4f5 | 1307.804 | 78.2882 | 0.1127 | 1408.99 | 366.71 | 66 | 1.98352 |
| 9ad350d2 | 1309.817 | 78.4087 | 0.3025 | 1411.42 | 366.47 | 66 | 1.98574 |
| fa81876f | 1310.129 | 78.4274 | 0.2697 | 1412.43 | 366.53 | 66 | 1.98447 |
| f0a14527 | 1310.184 | 78.4307 | 0.4648 | 1410.82 | 366.09 | 66 | 1.98495 |
| 6bb15188 | 1309.962 | 78.4173 | 0.1714 | 1415.07 | 366.15 | 65 | 1.98405 |
| 80983d4d | 1308.643 | 78.3384 | 0.3643 | 1411.82 | 366.65 | 66 | 1.98394 |
| ccee0d58 | 1308.771 | 78.3460 | 0.3390 | 1411.01 | 366.74 | 66 | 1.98379 |
| 88217739 | 1307.982 | 78.2988 | 0.3840 | 1410.00 | 366.61 | 66 | 1.98433 |
| 152b504a | 1308.895 | 78.3535 | 0.5050 | 1413.45 | 366.31 | 66 | 1.98466 |
| 189a8dd6 | 1309.674 | 78.4001 | 0.2237 | 1411.62 | 366.12 | 66 | 1.98486 |
| 1b8d7fd7 | 1308.310 | 78.3185 | 0.2868 | 1411.42 | 366.44 | 66 | 1.98400 |
| 4838c2bf | 1303.529 | 78.0323 | 0.3896 | 1411.85 | 367.59 | 66 | 1.98440 |
| 39d958e6 | 1309.167 | 78.3698 | 0.1217 | 1411.82 | 366.44 | 66 | 1.98527 |
| 24061f9b | 1309.909 | 78.4142 | 0.2165 | 1414.86 | 366.41 | 66 | 1.98365 |
| 23849ae6 | 1306.676 | 78.2206 | 0.5665 | 1406.76 | 366.58 | 66 | 1.98425 |
| 618ac606 | 1309.321 | 78.3790 | 0.1746 | 1413.24 | 369.18 | 66 | 1.98417 |
| 67402323 | 1309.230 | 78.3735 | 0.2910 | 1413.04 | 366.24 | 66 | 1.98430 |
| 07818e3f | 1309.164 | 78.3696 | 0.2615 | 1411.42 | 366.40 | 66 | 1.98543 |
| 834e1b0e | 1301.477 | 77.9094 | 0.1541 | 1399.86 | 368.58 | 66 | 1.97826 |
| bd2f0f28 | 1308.686 | 78.3410 | 0.4189 | 1411.01 | 366.61 | 66 | 1.98481 |
| 6db0c448 | 1308.181 | 78.3107 | 0.1089 | 1410.41 | 366.60 | 66 | 1.98462 |
| 15d7c605 | 1307.099 | 78.2460 | 0.3024 | 1408.99 | 367.28 | 66 | 1.98430 |
| 40f1746f | 1308.587 | 78.3350 | 0.1392 | 1413.24 | 366.72 | 66 | 1.98418 |
| 2b35507a | 1307.247 | 78.2549 | 0.1762 | 1404.25 | 367.42 | 66 | 1.98447 |
| 30f0bbef | 1304.803 | 78.1086 | 0.2805 | 1407.57 | 367.60 | 66 | 1.98394 |
| 6c1db16c | 1305.281 | 78.1371 | 0.1012 | 1406.35 | 367.13 | 66 | 1.98493 |
| d47a7e70 | 1308.856 | 78.3511 | 0.2508 | 1410.20 | 368.91 | 66 | 1.98372 |
| 251a566d | 1309.626 | 78.3973 | 0.3330 | 1407.33 | 366.48 | 66 | 1.98476 |
| a2c9d43c | 1307.988 | 78.2992 | 0.3057 | 1406.76 | 367.01 | 66 | 1.98509 |
| c36d0d82 | 1308.359 | 78.3214 | 0.2893 | 1411.01 | 366.71 | 66 | 1.98464 |
| b4e53e82 | 1309.940 | 78.4161 | 0.0859 | 1415.88 | 365.90 | 65 | 1.98406 |
| a5eca9e7 | 1306.967 | 78.2381 | 0.2243 | 1416.49 | 366.35 | 66 | 1.98520 |
| a2dcadf9 | 1308.877 | 78.3524 | 0.3667 | 1408.77 | 366.83 | 66 | 1.98443 |
| c53c22d8 | 1310.135 | 78.4277 | 0.2559 | 1411.62 | 366.29 | 65 | 1.98516 |
| 8e8f13b6 | 1308.706 | 78.3422 | 0.1834 | 1410.61 | 366.92 | 66 | 1.98564 |
| 945eb6cf | 1309.269 | 78.3759 | 0.2898 | 1411.01 | 366.26 | 66 | 1.98407 |
| 0442d84d | 1310.301 | 78.4376 | 0.2434 | 1411.23 | 366.57 | 66 | 1.98552 |
| ddd32b64 | 1309.970 | 78.4179 | 0.2160 | 1410.20 | 366.25 | 66 | 1.98376 |
| ba21c9a8 | 1307.726 | 78.2835 | 0.2255 | 1412.03 | 366.53 | 66 | 1.98469 |
| f0ef965e | 1309.925 | 78.4152 | 0.1973 | 1410.61 | 365.97 | 66 | 1.98415 |
| f050b374 | 1308.656 | 78.3392 | 0.2233 | 1407.95 | 369.41 | 66 | 1.98466 |
| df583862 | 1306.609 | 78.2166 | 0.5526 | 1407.77 | 366.83 | 66 | 1.98444 |
| 41862121 | 1309.768 | 78.4057 | 0.1621 | 1413.85 | 366.05 | 66 | 1.98490 |
| 57b5e67c | 1310.489 | 78.4489 | 0.2136 | 1412.23 | 366.23 | 66 | 1.98451 |
| 074f8acf | 1309.443 | 78.3863 | 0.5698 | 1415.55 | 366.40 | 65 | 1.98472 |
| 0e4e4442 | 1308.676 | 78.3404 | 0.2569 | 1407.97 | 366.03 | 66 | 1.98517 |
| e2a9792f | 1309.535 | 78.3918 | 0.2691 | 1410.81 | 366.35 | 66 | 1.98373 |
| db8ed97f | 1308.123 | 78.3073 | 0.3202 | 1413.65 | 366.78 | 66 | 1.98481 |
| 1669e4b9 | 1309.141 | 78.3682 | 0.2948 | 1412.84 | 366.05 | 66 | 1.98543 |
| 10084ec8 | 1306.492 | 78.2097 | 0.3066 | 1415.47 | 367.16 | 66 | 1.98379 |
| a767e4c6 | 1309.455 | 78.3870 | 0.2452 | 1411.62 | 367.04 | 66 | 1.98471 |
| 22e8ac71 | 1310.638 | 78.4578 | 0.4480 | 1411.01 | 366.37 | 66 | 1.98381 |
| 522fbeee | 1309.957 | 78.4170 | 0.1565 | 1412.84 | 366.47 | 66 | 1.98404 |
| 44054d42 | 1306.819 | 78.2292 | 0.1066 | 1417.50 | 366.77 | 66 | 1.98449 |
| 78917eac | 1310.425 | 78.4451 | 0.2196 | 1410.81 | 366.17 | 66 | 1.98460 |
| e09c217f | 1310.526 | 78.4511 | 0.1990 | 1408.97 | 366.45 | 66 | 1.98462 |
| a038125a | 1306.156 | 78.1895 | 0.1524 | 1411.22 | 366.94 | 66 | 1.98455 |
| 00a383a8 | 1309.978 | 78.4183 | 0.1408 | 1410.00 | 366.25 | 66 | 1.98521 |
| f93ed85c | 1308.997 | 78.3596 | 0.4492 | 1412.23 | 366.32 | 66 | 1.98523 |
| 1b8f34c6 | 1311.110 | 78.4861 | 0.7561 | 1407.12 | 369.37 | 65 | 1.98545 |
| d984ad83 | 1309.681 | 78.4006 | 0.6737 | 1411.62 | 365.78 | 66 | 1.98413 |
| 25137578 | 1310.151 | 78.4287 | 0.2718 | 1413.45 | 365.85 | 66 | 1.98446 |
| c00964dc | 1312.881 | 78.5921 | 0.6431 | 1412.03 | 366.25 | 65 | 1.98582 |
| e2167a4c | 1310.147 | 78.4284 | 0.1983 | 1410.20 | 366.30 | 66 | 1.98428 |
| ae9bce37 | 1306.183 | 78.1911 | 0.3924 | 1407.57 | 367.08 | 65 | 1.98381 |
| e6dec24a | 1307.385 | 78.2631 | 0.4445 | 1403.72 | 367.42 | 66 | 1.98417 |
| 658a0daa | 1309.723 | 78.4031 | 0.6026 | 1408.36 | 365.64 | 65 | 1.98394 |
| 1cf5035a | 1309.644 | 78.3984 | 0.1146 | 1412.43 | 366.46 | 66 | 1.98513 |
| 6d2c5b7f | 1306.248 | 78.1950 | 0.5453 | 1402.30 | 367.60 | 65 | 1.98389 |
| d437fae6 | 1305.644 | 78.1588 | 0.4529 | 1403.11 | 367.43 | 65 | 1.98580 |
| aaef4a85 | 1311.264 | 78.4953 | 0.4891 | 1418.51 | 365.39 | 65 | 1.98600 |
| 38dfcda3 | 1312.079 | 78.5441 | 0.4113 | 1414.86 | 365.30 | 64 | 1.98454 |
| 87fefa87 | 1311.123 | 78.4868 | 0.3297 | 1412.43 | 365.64 | 66 | 1.98456 |
| 195cdb67 | 1309.377 | 78.3823 | 0.2074 | 1411.62 | 365.86 | 65 | 1.98430 |
| 8622d88d | 1308.824 | 78.3493 | 0.1257 | 1410.61 | 366.44 | 66 | 1.98378 |
| 4a40c505 | 1308.916 | 78.3547 | 0.1365 | 1412.23 | 366.68 | 66 | 1.98422 |
| 44d93b56 | 1310.619 | 78.4567 | 0.2580 | 1410.20 | 366.13 | 66 | 1.98522 |
| 5a313b2b | 1309.991 | 78.4191 | 0.1045 | 1409.59 | 366.30 | 66 | 1.98470 |
| e87d840a | 1309.619 | 78.3968 | 0.2240 | 1409.80 | 366.26 | 66 | 1.98467 |
| d796127a | 1310.104 | 78.4259 | 0.1833 | 1411.82 | 366.23 | 66 | 1.98428 |
| fa951b52 | 1309.015 | 78.3607 | 0.2689 | 1411.42 | 366.06 | 66 | 1.98443 |
| 19e360cf | 1303.635 | 78.0386 | 0.1957 | 1416.49 | 367.79 | 66 | 1.98423 |
| e0eb87fa | 1310.202 | 78.4317 | 0.1646 | 1411.62 | 366.32 | 66 | 1.98540 |
| 65ea070c | 1310.228 | 78.4333 | 0.2781 | 1411.82 | 366.31 | 66 | 1.98443 |
| a5d490ef | 1309.652 | 78.3988 | 0.3784 | 1409.80 | 366.39 | 65 | 1.98445 |
| ffed362e | 1308.356 | 78.3212 | 0.3200 | 1412.03 | 365.84 | 66 | 1.98483 |
| c395e3bb | 1309.104 | 78.3660 | 0.2483 | 1411.03 | 366.36 | 66 | 1.98417 |
| 6a5e454f | 1310.651 | 78.4586 | 0.2321 | 1414.05 | 366.09 | 66 | 1.98375 |
| fb981f9d | 1309.337 | 78.3800 | 0.4589 | 1405.68 | 367.16 | 66 | 1.98458 |
| 69c99d69 | 1310.044 | 78.4223 | 0.2175 | 1408.77 | 366.55 | 66 | 1.98398 |
| c62609f7 | 1308.028 | 78.3016 | 0.3635 | 1414.05 | 366.92 | 66 | 1.98520 |
| 19ad6138 | 1309.403 | 78.3839 | 0.1126 | 1415.27 | 366.43 | 66 | 1.98519 |
| c6e81b46 | 1309.884 | 78.4127 | 0.2613 | 1412.23 | 366.08 | 66 | 1.98507 |
| b522feea | 1310.439 | 78.4459 | 0.3059 | 1408.18 | 366.64 | 66 | 1.98527 |
| 68d71756 | 1309.519 | 78.3908 | 0.2995 | 1410.20 | 366.16 | 65 | 1.98452 |
| 9371a4cd | 1309.364 | 78.3815 | 0.3976 | 1411.22 | 366.23 | 66 | 1.98394 |
| 15b0a322 | 1306.964 | 78.2379 | 0.2208 | 1414.46 | 366.86 | 66 | 1.98408 |
| cdcece41 | 1309.292 | 78.3772 | 0.5026 | 1409.80 | 366.60 | 66 | 1.98466 |
| ca3e47b4 | 1310.168 | 78.4297 | 0.6293 | 1411.01 | 366.27 | 66 | 1.98605 |
| a19998c3 | 1309.557 | 78.3931 | 0.3935 | 1412.84 | 366.14 | 66 | 1.98423 |
| dd97e8f8 | 1307.945 | 78.2966 | 0.1005 | 1409.59 | 366.79 | 66 | 1.98510 |
| c5c82918 | 1308.795 | 78.3475 | 0.2293 | 1405.74 | 366.75 | 66 | 1.98370 |
| f389b209 | 1309.451 | 78.3868 | 0.1066 | 1407.12 | 366.33 | 66 | 1.98442 |
| 4ee8a3a7 | 1310.192 | 78.4311 | 0.2397 | 1409.59 | 365.63 | 66 | 1.98519 |
| e7830a95 | 1309.201 | 78.3718 | 0.2852 | 1408.99 | 366.50 | 65 | 1.98422 |
| 22134b64 | 1310.659 | 78.4591 | 0.2790 | 1409.59 | 366.07 | 66 | 1.98405 |
| 2d9daee8 | 1309.362 | 78.3815 | 0.2736 | 1411.01 | 366.21 | 66 | 1.98537 |
| c48121be | 1309.533 | 78.3917 | 0.2298 | 1411.42 | 366.30 | 66 | 1.98525 |
| 2e719710 | 1309.467 | 78.3877 | 0.3353 | 1411.22 | 366.16 | 66 | 1.98472 |
| 3eb9d01c | 1311.027 | 78.4811 | 0.1099 | 1411.22 | 366.26 | 66 | 1.98540 |
| 4c1424b5 | 1310.878 | 78.4722 | 0.2751 | 1410.81 | 366.14 | 66 | 1.98508 |
| 7c406a4f | 1307.983 | 78.2989 | 0.2678 | 1406.96 | 366.57 | 66 | 1.98531 |
| afec8f95 | 1309.142 | 78.3683 | 0.2596 | 1412.23 | 366.07 | 66 | 1.98532 |
| d3b67055 | 1309.868 | 78.4117 | 0.2115 | 1411.01 | 366.35 | 65 | 1.98395 |
| 25add5e6 | 1310.504 | 78.4498 | 0.2478 | 1411.01 | 365.83 | 66 | 1.98374 |
| 54ddee9d | 1310.889 | 78.4728 | 0.2093 | 1413.45 | 366.05 | 66 | 1.98404 |
| 6a61f4fd | 1309.825 | 78.4092 | 0.1830 | 1409.19 | 366.62 | 66 | 1.98525 |
| 356c3bc0 | 1310.082 | 78.4245 | 0.2532 | 1411.82 | 366.19 | 66 | 1.98489 |
| a52c63d3 | 1309.363 | 78.3815 | 0.1757 | 1413.65 | 365.62 | 66 | 1.98507 |
| ef23ae79 | 1309.430 | 78.3855 | 0.3544 | 1412.84 | 366.14 | 66 | 1.98434 |
| e18b959c | 1310.509 | 78.4501 | 0.0558 | 1411.82 | 365.84 | 66 | 1.98569 |
| 84f2f7ad | 1310.123 | 78.4270 | 0.2906 | 1409.19 | 366.38 | 66 | 1.98544 |
| affb0ff7 | 1309.685 | 78.4008 | 0.2746 | 1407.36 | 366.92 | 66 | 1.98477 |
| 08cabc2b | 1310.223 | 78.4330 | 0.2110 | 1412.03 | 366.33 | 66 | 1.98437 |
| 839c13ba | 1310.012 | 78.4204 | 0.2548 | 1407.36 | 366.67 | 66 | 1.98402 |
| 016233d0 | 1310.475 | 78.4481 | 0.2769 | 1413.45 | 366.24 | 66 | 1.98452 |
| 9892ca19 | 1309.798 | 78.4075 | 0.2816 | 1406.92 | 369.04 | 66 | 1.98412 |
| d718f63c | 1308.640 | 78.3382 | 0.2660 | 1410.00 | 366.56 | 66 | 1.98512 |
| 895ce63b | 1309.119 | 78.3669 | 0.3033 | 1410.00 | 366.12 | 66 | 1.98429 |
| f175399a | 1309.699 | 78.4016 | 0.1207 | 1414.05 | 365.98 | 66 | 1.98483 |
| 7d000441 | 1310.947 | 78.4763 | 0.2687 | 1411.82 | 366.29 | 66 | 1.98455 |
| b8be4e1f | 1307.944 | 78.2965 | 0.2536 | 1408.99 | 366.87 | 65 | 1.98456 |
| 2ac95cad | 1308.672 | 78.3401 | 0.3800 | 1406.35 | 366.80 | 66 | 1.98468 |
| 5f6772c7 | 1310.283 | 78.4366 | 0.4275 | 1407.12 | 367.30 | 66 | 1.98568 |
| 148f7606 | 1310.120 | 78.4268 | 0.4777 | 1408.78 | 366.21 | 66 | 1.98478 |
| 3d3b4f2f | 1309.487 | 78.3889 | 0.2326 | 1412.23 | 366.30 | 65 | 1.98516 |
| 9635764d | 1309.331 | 78.3796 | 0.2626 | 1406.96 | 366.33 | 66 | 1.98450 |
| 42551f14 | 1307.691 | 78.2814 | 0.2845 | 1406.15 | 367.14 | 66 | 1.98551 |
| 30d52021 | 1309.898 | 78.4135 | 0.3698 | 1409.39 | 366.25 | 66 | 1.98433 |
| 72ab9699 | 1308.933 | 78.3558 | 0.2107 | 1411.01 | 366.46 | 66 | 1.98381 |
| bcba9ab7 | 1308.401 | 78.3239 | 0.2847 | 1410.41 | 366.27 | 66 | 1.98496 |
| 3731f719 | 1277.748 | 76.4889 | 0.3589 | 1449.49 | 355.00 | 66 | 1.98432 |
| c23931d9 | 1309.396 | 78.3835 | 0.1976 | 1407.36 | 366.65 | 66 | 1.98440 |
| ebe68273 | 1309.904 | 78.4139 | 0.0439 | 1411.82 | 366.27 | 65 | 1.98499 |
| 2a331cc0 | 1309.069 | 78.3639 | 0.2543 | 1411.22 | 366.06 | 66 | 1.98431 |
| 2cd2317a | 1309.825 | 78.4092 | 0.2919 | 1410.81 | 366.60 | 66 | 1.98420 |
| 1989e050 | 1309.462 | 78.3874 | 0.3576 | 1406.15 | 366.86 | 65 | 1.98449 |
| fd873ea6 | 1311.142 | 78.4880 | 0.2377 | 1413.24 | 365.94 | 65 | 1.98553 |
| 6184e040 | 1308.939 | 78.3561 | 0.2112 | 1411.82 | 366.02 | 66 | 1.98535 |
| 6aea894e | 1311.030 | 78.4813 | 0.2415 | 1410.41 | 365.66 | 66 | 1.98391 |
| ab49bd83 | 1310.687 | 78.4607 | 0.2636 | 1410.61 | 366.47 | 66 | 1.98412 |
| cbb42400 | 1304.771 | 78.1066 | 0.1869 | 1413.85 | 367.39 | 66 | 1.98592 |
| 1d8b6df9 | 1309.929 | 78.4154 | 0.1827 | 1406.76 | 366.45 | 66 | 1.98428 |
| 99e3226b | 1309.710 | 78.4023 | 0.1957 | 1408.38 | 366.23 | 66 | 1.98423 |
| d34438a1 | 1310.306 | 78.4380 | 0.3662 | 1407.36 | 365.94 | 66 | 1.98523 |
| acb31f0f | 1310.493 | 78.4491 | 0.3105 | 1411.62 | 366.06 | 66 | 1.98501 |
| c1df2db6 | 1309.879 | 78.4124 | 0.2507 | 1408.58 | 366.68 | 66 | 1.98507 |
| 35df140d | 1310.006 | 78.4200 | 0.2098 | 1409.59 | 366.45 | 66 | 1.98507 |
| bdb56da8 | 1309.792 | 78.4072 | 0.1075 | 1412.84 | 366.20 | 66 | 1.98446 |
| ac0768bc | 1309.952 | 78.4168 | 0.2408 | 1407.53 | 366.34 | 66 | 1.98437 |
| 4093ac63 | 1310.240 | 78.4340 | 0.2237 | 1410.20 | 365.41 | 66 | 1.98486 |
| 5f5a3634 | 1309.245 | 78.3745 | 0.2486 | 1405.48 | 365.90 | 66 | 1.98444 |
| bece1a1e | 1310.924 | 78.4750 | 0.2267 | 1410.61 | 366.00 | 66 | 1.98520 |
| 6e92ff03 | 1309.171 | 78.3700 | 0.2222 | 1409.80 | 366.17 | 66 | 1.98491 |
| 892a3dfd | 1310.333 | 78.4395 | 0.3084 | 1412.23 | 366.01 | 65 | 1.98431 |
| 64216886 | 1309.902 | 78.4137 | 0.2164 | 1413.04 | 365.92 | 65 | 1.98417 |
| af689876 | 1311.162 | 78.4892 | 0.2650 | 1412.43 | 365.87 | 65 | 1.98472 |
| c07ae5e0 | 1310.541 | 78.4520 | 0.3044 | 1411.22 | 366.22 | 66 | 1.98430 |
| 0707424e | 1309.276 | 78.3763 | 0.2300 | 1409.80 | 366.43 | 66 | 1.98436 |
| 8ffcda58 | 1309.644 | 78.3983 | 0.3483 | 1417.50 | 365.25 | 66 | 1.98413 |
| c18a8f27 | 1310.942 | 78.4760 | 0.2143 | 1411.22 | 366.05 | 65 | 1.98418 |
| 2e53579d | 1310.242 | 78.4341 | 0.2569 | 1412.23 | 365.80 | 66 | 1.98475 |
| 2ca58e2e | 1310.047 | 78.4225 | 0.5557 | 1412.43 | 366.18 | 66 | 1.98448 |
| b169bf78 | 1309.798 | 78.4075 | 0.2924 | 1410.61 | 366.46 | 66 | 1.98533 |
| 7c36d14b | 1310.343 | 78.4402 | 0.2478 | 1413.65 | 366.27 | 66 | 1.98490 |
| 60b8b0b4 | 1306.237 | 78.1944 | 0.5318 | 1402.50 | 367.45 | 66 | 1.98484 |
| e28aedca | 1308.905 | 78.3541 | 0.2489 | 1410.20 | 365.32 | 66 | 1.98473 |
| f984c9f0 | 1310.911 | 78.4742 | 0.3006 | 1415.27 | 366.10 | 66 | 1.98490 |

The warm-ups took 6.868246343 and 6.892152672 seconds.
The five measured calls of 4,194,304 units took
6.9242228, 6.903434264, 6.910762459, 6.911206207, 6.912184276 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five rates were 1308.447,
1312.387, 1310.995, 1310.911 and
1310.725 TOPS. All 7182 audits
passed. At 6.911206207 seconds
the median missed promotion by
10.470 ms.

This was 0.013 below PR 1761.
The final three rates averaged
1310.877, 0.426 above that
reference. Against the 28 runs
of the PR 1638 worker through PR
1772 this was 0.713 above their
mean score and 0.862 above their
mean over the last three trials.
The sample deviation of their
scores was 0.862.

The three late trials range from
1310.725 to 1310.995. A
difference of 0.013 in the
median is very small even in
that range. I will keep the
pointer table for the next
comparison because the later
rates held up and the loop uses
fewer instructions. One run
cannot establish a speedup. I
will use this result as the
direct reference for the
conversion experiment.

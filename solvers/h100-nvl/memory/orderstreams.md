# Overlapping the two order searches, 2026-12-20 UTC

In [r1954](inputbuffers.md), the W0 search reuses a
16 MiB slice of the W1 to W4 distance table and one
search state. The independent 100-node input and 102-node
square-layer sequences then run in series. In s1971 allocate
a separate 16 MiB and one extra state in the unused last
page of the activation ring. The model scratch uses
152,396,672 of 830,472,192 bytes. Aim to hide at least
150 microseconds of initialization during each timed call.

The raw model generator on the main stream publishes
`raw_ready` to the side stream. Run the W0 graph on the
main stream and the independent hidden search on the side
stream. Each resets only its own state. The hidden stream
can pack W5 using P4 without needing P0. Record
`labels_ready` on the main stream after the physical W0
rows and labels are ready. The only kernel which needs all
five orders is the repack of W1 to W4. Place that kernel
after a side-stream wait on this second event. Then signal
`packed`. The first input projection can proceed without
waiting for the repack. The first hidden grid still waits
for it. The paths when graph creation fails have the same
dependencies and launch shapes. The 31 kernels retained
their machine code on both CUDA 12.8.93 and 13.4.92,
targeting sm_90a with CUTLASS 3.9.2.

The host simulator uses vector clocks on the three streams
in the compiled dispatch structure. In addition to checking
which data must be present, it checks that the two orders
can overlap. The test covered all lengths from 1 through
101,376 and all eight combinations of graph and direct
launch for the orders and bundle. Each schedule includes
the first bundle, a full bundle and one more of the requested
length. This covered 811,008 schedules, 2,433,024 bundles,
55,148,544 grid launches and 405,508 uses of a bundle graph.
Ten broken paths failed. These include stale input labels
during repack and adding a dependency which prevents the
intended overlap.

## Combined worker

q1972 adds the [paired reset](pairreset.md) to s1971.
Only two kernels changed in the complete machine code on
each compiler. Their seed words, zero operand and all
immediate multipliers were checked again. The extracted
dispatch and reset tests are byte identical to the separate
s1971 and j1950 tests respectively. The two complete
workers tested here each matched eight standard digests,
six intermediate prefixes, three extra Rust cases and all
512 public outputs. The q1972 staging directory also passed
the standard and small host builds and its independent
12.8.93 compile reproduced all 31 kernels.

```sh
python3 s1971gen.py
python3 -c "import j1950gen; j1950gen.make('s1971','q1972')"
python3 pcode.py s1971 r1954
python3 pcode.py q1972 s1971
python3 jsass.py q1972
ulimit -c 0;python3 sstreamgen.py s1971;g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -Ipower -Is1971 -Ihdiag -fopenmp -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all sstream.cpp -o sstream >sstream.log 2>&1 || { head -10 sstream.log;exit 1; };./sstream;for f in {1..10};do rc=0; ./sstream "$f" >"snof$f.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "snof$f.log" || exit 1;done
python3 sstreamgen.py q1972
python3 jguard.py q1972
bash rmath.sh s1971
bash qmath.sh q1972
```

All commands are from the Broadwell scratch environment.
No device timing, GPU driver, measured score, efficiency,
spread, power, clock, temperature or CPU load is available
for these changes. The model permits overlapping the two
graphs. A device would have to show whether the overlap
offsets the scheduling and memory pressure. Retain the
workers as inconclusive candidates.

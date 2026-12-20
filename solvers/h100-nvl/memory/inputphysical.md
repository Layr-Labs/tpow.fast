# Physical order for the inline input, 2026-12-20 UTC

In [n2022](inputmulticast.md) the two-row clusters compute
16 input channels per block in the order that the first
hidden matrix consumes them. The 20 side blocks consume
the conventional projection, which computes 256 channels
at once. The goal is to save at least 20 changed bits on
the 512-bit transition proxy in the direct product.
This study also checks whether the extra indexing changes
any repeated device loop.

## Choice of order

Keep [s1971](orderstreams.md) for the two concurrent
ordering searches and four-slot side projection. Put
the 4096 labels from the W0 search in a temporary array
of 8192 bytes. The allocation now totals 152,404,864
bytes in the final 830,472,192-byte page. For each row
r in the reordered W0, take its original channel number
from `temporary[wire::packed(r)]`. The lane which writes
the associated bias also publishes this label as P0[r].
The 16-channel product reads W0 in the order
`wire::logical(k)`, so its consecutive physical indices
now retrieve consecutive search results. The column
repack of W1 continues to read the published P0.
The two concurrent order searches have disjoint tables.
Do not start the W1 repack until the P0 labels are written.

I used the 32 disjoint evaluation matrices from
[inputorder.md](inputorder.md). The inline metric uses
the same link weights applied to blocks of four quartets
with successor q+2 modulo four. The side metric applies
the original links to 64 quartets. The aggregate weights
the side by 160 and the main by 1792, since the latter
computes its 896 row tiles twice. The metric omits
startup, partial grids, draw from other circuits and
variation in cost between instruction shapes.

| Labels in W0 | Side | Direct | Weighted | Sample SD |
|---|---:|---:|---:|---:|
| Unchanged | 256.051 | 256.067 | 256.065 | 0.127 |
| Search output | 226.412 | 238.819 | 237.802 | 0.077 |
| Compose with packed | 239.654 | 228.283 | 229.215 | 0.054 |
| Compose with logical | 238.816 | 241.865 | 241.615 | 0.097 |

p2023 chooses the third row. The largest aggregate over
these matrices was 229.337 versus a minimum of 237.675
for the second row. No weight, input or dot product is
omitted. A device measurement must decide whether this
proxy has value.

## Independent tests

My first host extraction still packed the square matrices
before running the new W0 repack. It failed the W1 readback
comparison. Move the actual extracted W0 repack before
the W1 gather in the test, initialize all labels with
0xffff and check against the two independent index maps.
The CUDA implementation already has a stream wait before
the W1 gather. The updated CPU replay matched all 512 public
outputs, eight checked under sanitizers, six intermediate
prefixes and three additional comparisons to Rust.

A first version of the event checker did not detect a
removed input wait. It treated the launch order as also
publishing prior input. Strengthen it to require separate
evidence of input completion and launch ordering. The
stricter replay passed 1,622,016 schedules, 4,866,048
bundles and 110,297,088 launches. It caught all 15 defects
including the missed event. These tests cover every positive
bundle size, both settings of direct input, both order graph
options and the full-bundle graph choice. The test deliberately
requires the explicit input dependency even when a particular
implementation might order launches transitively.

The physical address replay covered 202,752 launch lengths
and 5,505,024 input vector stores. It detected eight deliberate
errors. The panel phase and transfer tests regenerated the
same source and metadata as n2022. The two compiler builds
on sm_90a each kept 30 of the 32 n2022 kernels identical.
The side input and W1 to W4 repack changed. Distance and
repack kernels for W0 bring the total to 34. No spills,
stack or local memory on either CUDA 12.8.93 or 13.4.92,
with CUTLASS 3.9.2. A separate staging build reproduced
all 34 device functions on 12.8.93 and passed the two
eight-unit host suites.

```sh
python3 p2023gen.py
python3 pcode.py p2023 n2022
bash p2023math.sh p2023
ulimit -c 0;python3 p2023strict.py p2023;g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -Ipower -Ip2023 -Ihdiag -fopenmp -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all p2023strict.cpp -o p2023strict >p2023strict.log 2>&1 || { head -10 p2023strict.log;exit 1; };./p2023strict|tee p2023strict.out;for f in {1..15};do rc=0; ./p2023strict "$f" >"pnob$f.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "pnob$f.log" || { echo Missed "$f";exit 1; };done
ulimit -c 0;python3 p2023cover.py p2023;g++ -Ip2023 -std=c++17 -march=native -Wall -Wextra -Werror -O3 -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all p2023cover.cpp -o p2023cover >p2023cover.log 2>&1 || { head -10 p2023cover.log; exit 1; };./p2023cover;for i in {1..8};do rc=0; ./p2023cover "$i" >"p2cbad$i.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "p2cbad$i.log"|| { echo "uncaught $i";exit 1; };done
mkdir -p p2023audit
cp nphase.cpp p2023audit/nphase.cpp
cd p2023audit
python3 ../nphasebuild.py ../p2023
python3 ../ntrace.py ../p2023
cmp nmeta.h ../nmeta.h;cmp ntrace.cpp ../ntrace.cpp
cmp ../n2022/inline_input.cuh ../p2023/inline_input.cuh
cmp ../n2022/schedule.cuh ../p2023/schedule.cuh
cmp nphase.cpp ../nphase.cpp
sha256sum nmeta.h ntrace.cpp nphase.cpp
cd ../power;python3 istats.py nval.csv|awk '{print $1,$2,$8,$9}';cd ..
(cd power
g++ -std=c++17 -O3 -march=native -Wall -Wextra -Werror -fopenmp -fno-strict-aliasing -I../p2023 npower.cpp -o npower2
OMP_NUM_THREADS=3 ./npower2 1701 1733 0 >nval2.csv
cmp <(LC_ALL=C sort nval.csv) <(LC_ALL=C sort nval2.csv)
python3 istats.py nval2.csv |awk '{print $1,$2,$8,$9}')
(cd p2023audit
ulimit -c 0;g++ -std=c++17 -Wall -Wextra -Werror -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all nphase.cpp -o nphase
./nphase > nphase.out;cmp nphase.out ../nphase.out
g++ -I../p2023 -std=c++17 -march=native -Wall -Wextra -Werror -O3 -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all ntrace.cpp -o ntrace >ntrace.log 2>&1 || { head -10 ntrace.log; exit 1; }
./ntrace;for i in {1..12};do rc=0; ./ntrace "$i" >"ntbad$i.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "ntbad$i.log"|| { echo "uncaught $i";exit 1; };done)
```

These were Broadwell host and compiler tests. No GPU score,
percentage of peak, spread, clock, board power, temperature
or CPU utilization was available. Keep as a separate
experiment from the FP64 register initialization.

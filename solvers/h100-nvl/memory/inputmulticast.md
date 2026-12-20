# Two rows of eight in the first product, 2026-12-20 UTC

In [f1748](wideinput.md) sixteen ranks consume the same
short input. A rank produces sixteen channels on alternate
panels, giving each group of 64 rows a 1,024-byte slice
to send to fifteen peers. Each rank reads its own W1.
Can a second row and multicast save enough traffic to
pay for making the input twice? The target before testing
was 0.3% on the whole call. This is a new kernel for the
first product. The dispatch, original input projection,
side rows, partial bundles, later products, CPU suffix and
digest remain identical to [f1611](directinput.md).

## Geometry

- Each 16-block cluster now covers two independent 192-row
  tiles and 2,048 output columns. Within a 128-turn strip
  the two logical rows take consecutive sets of 64 tiles
  each, then repeat with the complementary output half.
  Adjacent strips start on opposite halves. The setup caches
  both corresponding sets of W1 biases.
- In every K128 step each rank makes 16 input channels using
  two 64 by 16 by 32 products. It writes local words and
  sends 16-byte messages to the other seven ranks in the
  same row. The three groups together send 21,504 bytes
  each step. Each group declares 7,168 bytes to its local
  ready barrier. The first adds 32,768 bytes on refill.
- At each refill every rank issues a multicast of the low or
  high 16 KiB of W1 to its own block and its mate eight ranks
  away. At the column change the first three slots are
  refreshed even though the K indices repeat. Each group
  credits its own eight-rank row and the extra W1 partner.
  The empty barrier therefore has 27 arrivals. This includes
  a release to the weight peer when both reuse their halves.
- These credits also cover time ordering between phases.
  Every next X delivery needs the sender's previous empty
  wait. On a retained weight, the reciprocal wait of the
  receiver is important. For step g the reader must first
  publish g+2 before returning g, except in the final drain.
  That publish follows an empty wait on g−1, which includes
  the partner's return of g−1. The partner issued g before
  that return. On the final steps fresh weights restore
  the direct dependency. No data are exchanged outside the
  cluster.
- All layers keep their raw weight values and matrix sums.
  The side launch of 20 blocks covers the other 160 tiles
  of 192 rows. Grid occupancy, graph or partial fallback
  decisions are inherited from f1611.

For one full main grid, 416,416 half refills and 42,336
retentions request 6,822,559,744 weight bytes. f1748
requested 13,634,109,440 bytes. The difference is
6,811,549,696 bytes before caching. Outgoing activation
traffic per rank per tile drops from 737,280 to 688,128
bytes. The price is twice as many short products and a
rendezvous before replacing the one short input slot.

## Compiler study

n1973 kept two short input slots and used W1 bias directly
from global memory. The CUDA 13.4.92 main kernel spilled
124 bytes in each direction. n1974 to n2021 use a single
slot. The last multiply that reads it is in an earlier
commit group than the pending large product. After a wait
to depth one that short product has retired. Rendezvous
all 384 threads and allow thread zero to refill the short
input while the large product operates on another shared
buffer. Also tested later placement of this rendezvous,
two bias load positions, an explicit warp broadcast of the
multicast mask, and three unroll factors for the send loop.

Of these 48 builds, 32 spilled 16 bytes in each direction.
All 16 clean builds used the two-way unroll. All 16 also
passed with 12.8.93. n2022 keeps the n1985 schedule, with
earliest safe refill, early bias loads and a broadcast mask.
Dynamic shared memory is 221,240 bytes. Both full workers
have 32 kernels. Only the opening kernel differs from f1611
on each compiler. CUDA 13.4.92 emits 1,728 instructions
and CUDA 12.8.93 emits 1,744. Both use 168 registers and
neither spills. C7519 remarks on 12.8 concern inherited
projection functions. Target sm_90a and CUTLASS 3.9.2.

## Independent host checks

```sh
python3 n1973gen.py
python3 n1974gen.py
bash fprobe.sh n1985 13
python3 n2022gen.py
python3 pcode.py n2022 f1611
bash nmath.sh n2022
ulimit -c 0;python3 ntrace.py n2022;g++ -In2022 -std=c++17 -march=native -Wall -Wextra -Werror -O3 -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all ntrace.cpp -o ntrace >ntrace.log 2>&1 || { head -10 ntrace.log; exit 1; };./ntrace;for i in {1..12};do rc=0; ./ntrace "$i" >"ntbad$i.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "ntbad$i.log"|| { echo "uncaught $i";exit 1; };done
ulimit -c 0;python3 ncover.py n2022;g++ -In2022 -std=c++17 -march=native -Wall -Wextra -Werror -O3 -fno-strict-aliasing -fsanitize=undefined,bounds -fno-sanitize-recover=all ncover.cpp -o ncover >ncover.log 2>&1 || { head -10 ncover.log; exit 1; };./ncover;for i in {1..8};do rc=0; ./ncover "$i" >"ncbad$i.log" 2>&1 || rc=$?; [[ $rc == 134 ]] && grep -q Assertion "ncbad$i.log"|| { echo "uncaught $i";exit 1; };done
ulimit -c 0;python3 nphasebuild.py n2022;g++ -std=c++17 -Wall -Wextra -Werror -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all nphase.cpp -o nphase && ./nphase | tee nphase.out
```

- The arithmetic replay runs the two row groups on separate
  data with actual local and remote addresses. Every word
  of the eight destinations per group was covered once. Both
  full and tail rows matched the canonical dot products. The
  eight standard digests, six intermediate prefixes, three
  extra Rust references and 512 full public outputs matched.
- The extracted control flow covers 1,376,256 short and large
  pairs, 43,008 group outputs, 14,336 short input requests
  and all held W1 panels. Twelve negative controls failed.
- All 16,896 output tiles, 917,504 half-panel addresses,
  5,505,024 input vectors, 202,752 bundle configurations,
  69,697,536 regular transfer requests and 16,777,216
  weight offsets passed. Eight altered controls failed.
  The extracted stream model was identical to f1611.
- The separate event model checked 78 schedules including
  lengths 63 through 66 and 127 through 128. It covered
  35,324,736 nodes and 88,300,576 edges. Of 15,762,432
  remote fragments, 1,098,026 arrived before the receiving
  block's own empty notification. The sender already had
  the required reader credits. Net byte counts ranged from
  −54,272 to +54,272 and terminated at zero. Fifteen broken
  schedules were detected, including a missing multicast half
  and an incorrect completion size.

These are CPU-only scratch diagnostics on Broadwell.
Keep n2022 for a hardware run. There was no GPU, driver,
measured time, throughput, peak percentage, spread, power,
clock, temperature or CPU core measurement. The event tests
cannot determine device progress or bandwidth.

# Input buffers and independent ordering, 2026-12-20 UTC

## r1954

The [input product](inputorder.md) already used the two-stage
asynchronous [g1293](inputgroups.md) transfer. 0xChqrles
described a four-stage ring in `b2bca8b4`. Check the
effect on code generation of allowing the input producer to
advance further before it waits for both blocks' readers.
Aim to save 30 microseconds per full bundle relative to i1810.
The transport and exact per-block byte counts stay fixed.

r1951 through r1960 use one to ten slots and compute the slot
and phase from the step number. r1961 through r1970 roll the
two counters and invert the phase on wrap. Each stage adds
8,192 bytes of data. A 256-byte control block holds two
barriers per stage and a separate weight barrier. The latter
is placed after all full barriers. Shift the eight W0 panels
in both the load and the matrix descriptor by the same amount.
At four stages use 172,288 bytes of dynamic shared storage,
and at ten use 221,440. Four and eight permit division and
remainder by powers of two. Keep four for the complete worker.

All 20 CUDA 13.4.92 input kernels passed the compile check.
The repeated 128-channel half cost 155 static instruction
slots and had zero of 128 quantization operand pairs of
the same parity. The direct four-slot kernel used 164
registers, against 166 for the rolling variant. On 12.8.93
the eight screened kernels, including both four-slot cases,
had no spills and 156.5 slots per half. In r1954 the other
30 kernels have identical native code to i1810 with both
toolchains.

## Checks

From actual source, check every possible trip count of
each pair for both 42 and 66 pairs, including the first
turn, the last partial round and an inactive pair.
All 62,817,000 producer and consumer slot and wait pairs
agreed. Keep the existing asynchronous payload and release
model. Across 4,140 schedules of up to 302 turns and the ten
depths, check 28,748,980 events, 63,765,700 edges and
239,129,600 logical 16-byte messages. For short runs each
message arrives separately. For runs longer than 16 turns, use
512-byte groups throughout. Observed
transaction counts ranged from −4096 to +4096 as arrivals
and promises were interleaved. All terminal counts were zero.

A random schedule sometimes failed to expose a deliberately
missing empty wait at large depths. Add an adversarial
producer-first schedule that holds the consumers until all
eligible producers stall. Now all nine broken controls fail
at every depth, including bad byte counts, parity, repeated
and omitted delivery, missing publication or release,
producer reuse without a wait and a cycle. The test models
the documented event relationships. It cannot measure GPU
progress, stalls or contention.

```sh
python3 r1951gen.py
bash eprobe.sh r1954 13
python3 gscan.py single/r19??-13/asm
ulimit -c 0;python3 rphase.py;for r in A B;do g++ -O3 -march=native -std=c++17 -Wall -Wextra -Werror -fsanitize=undefined,bounds -fno-sanitize-recover=all rphase"$r".cpp -o "rphase$r" && "./rphase$r" | tee rphase"$r".out || exit 1;done
python3 pcode.py r1954 i1810
bash rmath.sh r1954
```

The Broadwell replay matched eight standard digests, six
prefixes, three extra Rust cases and all 512 public outputs.
Compiles use sm_90a and CUTLASS 3.9.2. No local GPU,
driver, score, efficiency, spread, clock, board power,
temperature or timed host usage. Keep for integration.
Hardware speed remains inconclusive.

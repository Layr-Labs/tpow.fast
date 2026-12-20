# Input projection work groups and buffer ownership, 2026-12-20 UTC

In the [u775 input projection](embeddinghalves.md) each pair
of blocks computes 128 rows of inputs with 4,096 output
channels. A block keeps eight panels of 256 output channels.
Two groups compute 64 rows each, issuing a pair of 64 by 128
products and consuming the results in order. A third group
generates 4,096 bytes of inputs and writes both its own
and its partner's shared memory. The two sides fill separate
halves of an 8,192-byte buffer. The original loop meets at
a cluster barrier on each turn. The proposed changes aim to
hide variation in the time to complete these turns. The
input product has only 64 terms so even an appreciable
speedup here would be a small saving over the whole run.

## Four independent groups

Each of four groups owns one 64-row band and one
128-column half of every panel. This gives another way
to overlap the integer output conversion and the shared
loads. Each group issues two consecutive K32 instructions
for its 64 accumulators, commits once, waits for zero
outstanding groups, then consumes the same pairs of
adjusted biases. There are 640 threads including the
128 input producers. Both launch bounds and launch
parameters change. The input generator is unchanged
apart from its starting thread number.

Screened 36 assignments and unrolls for two, three or
four readers. Every four-reader variant spilled. In
g1121 the spill was a single 32-bit row increment.
The next 52 trials tried unsigned masks, re-forming
lane position and separating loop variables. Nineteen
compiled without spills on 13.4. g1167 assigns the low
bit of the group number to the band and the next bit
to the half. The panel number advances from zero to
seven. Among the next 36 attempts at moving fixed
expressions out of that loop, ten compiled without
spills on 13.4. g1226 still spilled on 12.8. In g1228
broadcast the group number from lane zero and reuse
the resulting band, half, descriptor and destination
offsets. The four groups have identical instruction
counts and disjoint output addresses.

## Two alternating buffers

g1245 and g1269 start from u775 and g1228 respectively.
There are two full and two empty barriers in each
block, separate from the weight barrier. There is a
cluster meeting after initialization and another
before exit. Each producer group can compute the next
inputs in registers. Before overwriting an old slot
it waits for the empty phase of step minus two. After
storing the local and remote halves, a cluster proxy
fence and producer barrier precede the arrivals to
both destinations. Each reader waits for the local
full phase, uses the proxy fence and computes all its
products, ending with no outstanding matrix reads.
The group meets and two lanes send release messages,
one to each producer. Each destination expects two
publications and twice its number of reader groups
for reuse. The parity used for full is bit one of
the step. The previous empty phase uses the opposite
bit. The design includes the final empty arrivals
even where a later producer does not need them.
No subsequent phase is entered without a successful
wait for the previous one. A new full phase cannot complete until both producers
have observed their previous empty phases. A new
empty phase requires both blocks to have consumed
their respective full phases.

Thirty of the 48 variants compiled without spills on
13.4. The four-reader versions only fit when generating
before the reuse wait and returning the last empty
credits unconditionally. Options included per-warp,
per-group and whole-reader releases.

## Asynchronous remote stores

g1293 and g1317 replace the two remote vector stores
by two asynchronous stores. Each targets its peer's
shared array and the full barrier of that same peer
at the corresponding slot. The remote completion
count is 128 lanes times two stores times 16 bytes.
After the local stores, local proxy fence and group
barrier, a single local lane adds 4,096 to the
transaction count and arrives. The full phase now
expects one such arrival. Its pending count prevents
early completion even if the entire remote payload
has arrived first. Every reader acquires its local
full phase and uses the async proxy fence before
using shared memory as a matrix operand. The final
meeting remains. The group releasing the slot only
has to finish its reads of local shared memory.
After the matrix wait and the reader barrier, use
the PTX 8.6 local shared release fence followed by
a relaxed cluster arrival, keeping the previous
release arrival for older toolkits. The global
output stores do not publish or protect these slots.

The [PTX store semantics](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-st-async),
[fence scopes](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-membar)
and [barrier phases](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier-primary-phase)
matter here. Do not apply a local-only release to
the producer in the original direct remote store path.

## Static comparison

CUDA 13.4.92, sm_90a, complete worker builds. Slots
per half count the shortest backward branch containing
the multiply loop, normalized to one 64 by 128 result.
The last column counts MEMBAR.ALL.GPU in the entire
function, including entry and exit. It is not a
dynamic count.

| Input | Threads | Registers | Code slots | Slots per half | GPU fences |
|---|---:|---:|---:|---:|---:|
| u775 | 384 | 166 | 2232 | 155 | 5 |
| g1167 | 640 | 96 | 1976 | 176 | 5 |
| g1228 | 640 | 95 | 1952 | 159 | 5 |
| g1245 | 384 | 164 | 1944 | 155 | 5 |
| g1269 | 640 | 96 | 1808 | 161 | 5 |
| g1293 | 384 | 164 | 1936 | 155 | 2 |
| g1317 | 640 | 96 | 1792 | 161 | 2 |

The last screen used 48 combinations of byte completion,
local release and group size. Thirty-six fit on 13.4.
Both g1293 and g1317 use exactly two STAS.128 and no
GPU-wide fence inside either repeated loop. Both toolkits
show this. CUDA 12.8.93 uses 166 and 96 registers and
156.5 and 162 slots per half respectively. All six
finalists have zero local or stack allocation and
preserve the remaining 21 kernels byte for byte on
both toolkits. All input conversion IMAD register pairs
checked have opposite parity.

## Checks

Scratch commands on a CPU-only host. Both complete builds
use the same CUDA build setup as [the earlier input study](embeddinghalves.md).

```sh
python3 g1121gen.py
python3 g1157gen.py
python3 g1209gen.py
python3 g1245gen.py
python3 g1293gen.py
for a in g{1121..1340}; do bash eprobe.sh "$a" 13; done
python3 gscan.py single/g{1121..1340}-13/asm
python3 gverify.py g{1121..1244}
g++ -std=c++17 -Wall -Wextra -Werror -O1 -fsanitize=undefined,bounds -fno-sanitize-recover=all gverify.cpp -o gverify
./gverify
for i in 1 2 3 4; do ./gverify "$i"; done
python3 gphasebuild.py
python3 g1293phase.py
for t in gphase g1293phase; do
  g++ -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all -Wall -Wextra -Werror "$t.cpp" -o "$t"
  "./$t"
done
bash gmath.sh g1167
bash gmath2.sh g1228
bash jemath.sh g1245
bash jgmath.sh g1269
bash jemath.sh g1293
bash jgmath.sh g1317
python3 ncompare.py u775 g1167 g1228 g1245 g1269 g1293 g1317
python3 gscan.py v1?/{u775,g1167,g1228,g1245,g1269,g1293,g1317}-art/asm
```

All 124 original mappings cover every input vector,
bias and result lane exactly once per intended use.
Four damaged controls failed as intended. The first
phase checker had an undefined 32-bit shift in its own
all-lanes mask. Special-cased width 32 there and ran
again under sanitizers. The first 48 handoff variants
passed 3,840 randomized executions of 323,328 paired
steps, 16,657,856 events, and five negative controls.
The next checker normalized each of the 48 new
sources to the exact earlier matching layout after
checking every difference, including peer rank,
byte promises and both vector addresses. Another
3,840 executions covered 23,058,128 events and
110,362,624 remote 16-byte vectors. Modeled delivery
units were one vector on short sequences and one
warp's vector instruction on longer sequences.
The transaction count reached both -4,096 and
+4,096. Local publication was last on 147,780 phases
and remote completion last on 283,324. Nine damaged
cases on byte-tracking variants included missing,
duplicated, overcounted and undercounted payloads.
Every damaged control failed. A model does not
test hardware execution or forward progress.

Each finalist passed the CPU reproduction of packed
operations against 512 public outputs, eight smaller
checks, six activation prefixes and three additional
reference results. No local GPU, driver, runtime
measurements, performance score or telemetry. Keep
g1293 as the lower-risk two-reader experiment and
g1317 as a four-reader alternative. Performance of
both is inconclusive pending hardware.

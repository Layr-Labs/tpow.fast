# H100 NVL research screen, 2026-12-27

Control `03d4f535488f`. This is a research note. The production solver
and its switches are unchanged. No new ranked trial. The Mac has no
NVIDIA device. The only measurements below are compiler output and host
checks. The reference [PR 2769](front_whole.md#official-result) scored
1314.648 TOPS. A 50 basis point gain over 1313.038 requires 1319.60319
TOPS. None of the ideas below has demonstrated that gain.

## First experiment to profile – return two Y1 visits together

Y1 is the activation buffer between the first two hidden products.
The proposed change keeps all arithmetic, weights and publication
frequency intact. Its purpose is to remove half the reader releases and
roughly half the writer polls, without any extra cluster notifications.

| Where in [tpow_solver.cu](../tpow_solver.cu) | Change to screen |
| --- | --- |
| 651–663, 1185–1196, 10574–10598 | Replace the overlapping 22 panel-pair slots per row with two independent banks of 16. Expand both 88-entry tables to 128 and use six Y1 pages. |
| 4174–4175, 4327–4328, 4346–4349 | Preserve the producer and all three reader geometries. Keep the existing page parity choice and 4 KiB sector offsets. |
| 1344–1364, 4282, 4781 | Acquire the matching parity word before the first TMA load. Retain the async proxy fence. |
| 3914–3925, 4758, 4908 | Publish each completed visit immediately to its own parity word. At step zero publish visit `iter-1`. At exit publish `my_steps-1`, including a single unpaired even visit. |
| 4700–4711 | Replace the step-8 prefix return with an odd-visit step-14 return **after** both last copies complete and **before** waiting for the next publication. Gate reuse at step 14 of each noninitial even writer visit. Keep the writer's local barrier every visit. |
| 9300, 10854–10856 | Reuse reserved words within the existing 32-word stride per row. Check reset on admission failure and replay. Keep standalone, mixed-edge, CUDA 12 and supplemental paths out of the experiment. |

For pair number j starting at zero, use three words per row. Writers
publish 48 credits per visit. Readers acquire 48(j+1) on the even and
odd words independently. Each of the 16 readers adds one to the third
word after the odd copy. Before writing visit 2j with j positive, each
writer acquires 16j on that word. Its subsequent odd write is covered
by the same wait. The existing zeroing covers all three words.
In the two-word variant combine the odd publication and return. Readers
then wait for 64j+48 on the odd word, writers wait for 64j there.
Both designs rely on the next pair being unable to publish until every
reader returned the previous one.

At 10,296 visits the active path issues 658,944 reader releases per
full bundle across the four rows. Pairing requires 329,472. Producer
publication count stays unchanged. The extra live Y1 data is 1.875 MiB
(4.125 to 6 MiB). The reservation grows by one 2 MiB page and moves
the head page. In [an earlier layout trial](sharedopeningresult.md)
changing footprint and retirement together lost 15.579 ms. Separate
the effects this time.

**Test order.** Compare control against six-page placement alone,
then against the same placement with paired returns. The placement-only
build keeps the earlier prefix wait and still waits each visit before
the next write. Before scoring, stress skew between writers and
readers, delayed last copies, tails, graph capture and admission replay.
Verify bit-exact outputs at arbitrary first units. A host model cannot
establish the completion order of a CUDA kernel. In particular verify
that the step-14 issuer has observed stage 14 and that its phase-1
wait on slot 1 observes stage 15 before returning both slots.
See the [PTX asynchronous copy rules](https://docs.nvidia.com/cuda/parallel-thread-execution/#data-movement-and-conversion-instructions-cp-async-bulk)
and [CUTLASS pipeline description](https://github.com/NVIDIA/cutlass/blob/main/media/docs/cpp/efficient_gemm.md).
Profile the opening kernel in alternating warmed runs. Reject if the
later return stalls the next visit, if cache misses or spills eat the
time saved, or if the measured median cannot improve beyond noise.

## Other decisions

* **Opening side role, stop.** At 4969–4980 only roles below four
  enter the online L2 body. In a scratch build at 4134 I forced
  `cta_meta = (sm_role << 2) | ((14u + (blockIdx.x & 1u)) << 4)`
  for Front. CUDA 13 emitted identical side instructions before and
  after in both builds. SHA-256 prefixes over the instruction lines
  were `61cafc09a4c76e4d` for control and `7c0f7c04b6badebe`
  with `-DTPOW_FRONT_WHOLE=1`. The compiler already did the work.
* **Closing Y3 temporal batching, unsafe as proposed.** At 3215–3217
  the reader credit also orders projection reductions. For odd strip s
  the required visit s+3 is even. Deferring that credit until s+4 can
  let the step-3 pack and clear at s+5 run early. The stage-14 wait
  at 5530 follows the pack at 5540 within each visit. Keeping the
  original wait can instead block the very publication needed to
  obtain the paired return. Changing the slab alone is insufficient.
* **Closing representative, defer.** At 6066–6071 one block per
  row could return four credits only with proof of all peer copies
  and head writes. Local multicast completion alone is insufficient
  evidence. [Prior grouped returns](rowofreturnsresult.md) used a
  later slot acquire and lost time. Check the cluster scope and
  all incoming lanes at 2034–2042, 2115–2145 and 5693 before any
  experiment here.
* **Accumulator start and extra panels, low priority.** The first
  multiply at 6013–6030 could avoid L4 refills only with matching
  bias compensation and preserved projection carry guards. A similar
  [opening trial](https://github.com/Layr-Labs/tpow.fast/pull/2278)
  fell from 1314.675 to 1302.384 TOPS. Five 32 KiB weight panels and
  three 24 KiB activation panels already require 232 KiB before
  barriers or bias. See [narrow-turn results](fivepanelsresult.md).
* **Bundle reset, profile only.** The clears at 9300 and 9403 are
  infrequent. Check the timeline for a real gap before adding another
  dependency to graph capture. See [split graphs](splitgraphsresult.md).

## Offline CUDA screen

Linux ARM64 container on macOS, CUDA 13.4.92, CUTLASS 3.9.2, sm_90a.
Each entry is static instruction slots including padding / registers.
All listed opening kernels compiled without spills. No runtime, cache
or power inference follows from these counts.

| Build | 4×4 | 4×2 | Side |
| --- | ---: | ---: | ---: |
| Control | 4264 / 166 | 1808 / 163 | 8480 / 168 |
| Six pages alone | 4264 / 166 | 1816 / 163 | 8480 / 168 |
| Two words, offsets 0 and 8 | 4296 / 166 | 1832 / 166 | 8504 / 168 |
| Three words, offsets 0, 8 and 16 | 4288 / 166 | 1824 / 167 | 8496 / 168 |
| Three words, offsets 0, 1 and 2 | 4288 / 166 | 1824 / 167 | 8496 / 168 |

I excluded a scratch build whose ordinary and terminal publisher used
different strides. The corrected compact layout uses stride one at
both sites. Prefer the three-word version for a first correctness
test because the publisher and return counts are independent.

The following compiler-only recipe uses a disposable copy of the
control with the repository mounted read-only at /repo. Apply this
line-numbered screen only to the pinned revision with its defaults.
It does not implement fallback or configuration guards for production.
For placement alone use just the substitutions at 653–662, 1188 and
10576–10596. For compact words substitute 1 and 2 for the new word
offsets 8 and 16 at 1345, 4704, 4758 and 4908.
For the two-word build use the spaced version below with the return
at word 8 on line 4704. At 1345 use `(visit & 1u) * 8u` for either
wait. Set `epoch` at 1349 to 64 for odd visits and 48 for even.
Use `epoch * (visit >> 1u) + (Read ? 48u : epoch)` at 1351.

```sh
set -e
cd "$(mktemp -d)"
src=/repo/solvers/h100-nvl
cp "$src"/*.cu "$src"/*.cpp "$src"/*.cuh "$src"/*.h .
sed -i '
653,662{s/\[88\]/[128]/g;s/22u/32u/g;s/\* 6u/* 16u/g;}
1188s/? 5u/? 6u/
1345s/ \* row;/ * row + (Read ? (visit \& 1u) * 8u : 16u);/
1351s/epoch \* visit + (Read ? 48u : epoch)/(Read ? 48u : 16u) * ((visit >> 1u) + 1u)/
4704s/c_pipe.prod_done +/c_pipe.prod_done + 16u +/
4701s/t + 2u == kY1Prefix/t == 14u \&\& (iter \& 1u)/
4702s/((kY1Prefix - 1u) \/ 2u) \& 1u/1u/
4709s/if (iter)/if (iter \&\& !(iter \& 1u))/
4758s/c_pipe.prod_done +/c_pipe.prod_done + ((iter - 1u) \& 1u) * 8u +/
4908s/Front ? kY3CounterStride/Front ? ((my_steps - 1u) \& 1u) * 8u + kY3CounterStride/
10576,10596{s/\[88\]/[128]/g;s/88u/128u/g;s/22u/32u/g;}
' tpow_solver.cu
/tools/cuda/bin/nvcc -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -I. -I/tools/cutlass-3.9.2/include -I/tools/cutlass-3.9.2/tools/util/include --expt-relaxed-constexpr -Xptxas=-v -cubin tpow_solver.cu -o w.cubin
/tools/cuda/bin/nvdisasm -c w.cubin >sass
awk '/^[[:space:]]*\.section[[:space:]]+\.text/ {if (ok) print n, tma; n=tma=0;ok=$0~/hidden_pipe_l12.*Lb1|hidden_pipe_front_side/; if(ok)print substr($0,1,95)} ok && /\/\*[0-9a-f]+\*\// {n++;if(/UTMALDG/)tma++} END{if(ok)print n,tma}' sass
```

## Reproducible host check

Run from the repository root with Python 3. This checks address sets,
abstract per-row credits and target counts. It assumes readers return
only after both visits complete. It does not simulate device timing,
thread scheduling or memory visibility. The negative controls model a
shared word counting a later publication early, a writer waiting for
returns before it can publish the odd visit, and a reader polling
the next pair before it can release the current pair.

    sed -n '/^```python$/,/^```$/p' solvers/h100-nvl/memory/y1_pair_screen.md | sed '1d;$d' | python3

Result on macOS with Python 3 was 98,304 sector checks over 64 page
signatures, 2,417 counter states per protocol and 10,296 prefixes.
All three negative controls were detected.

```python
# Python 3, no dependencies. Pages are numbered relative to the Y1 region.
def sectors(i, phases):
    def four(k):
        page, window = k >> 5, (k >> 3) & 3
        bit = (k ^ (k >> 1) ^ (k >> 2) ^ window ^ (phases >> page)) & 1
        return page*512 + window*128 + (k&3) + ((k&4)<<1) + (bit<<5)
    n = (i % 32)*4 + i//32
    main = four(3*(n//2) + n%2)
    tail = four(3*(n//2) + 2) + (n%2)*16
    for panel in (0,64):
        for start, offsets in ((main,(0,4,16,20)),(tail,(0,4))):
            for offset in offsets:
                yield start + panel + offset

checked = 0
for phases in range(64):
    seen = set()
    for parity in (0,1):
        for row in range(4):
            for t in range(16):
                pair = t ^ (14 if parity else 0)
                i = row*32 + (parity ^ 1)*16 + pair
                for block in sectors(i, phases):
                    assert 0 <= block < 6*512 and block not in seen
                    assert bin(block & 0xab).count("1")%2 == (phases >> (block//512))&1
                    seen.add(block)
    assert len(seen) == 1536
    checked += len(seen)

# Explore a single row, allowing publication deltas to arrive in any
# order across words, including the final split +1 posts. One vote per
# reader after its two complete reads. Assume eventual propagation.
def explore(mode):
    reached = set()
    todo = [(0,0,0)]
    while todo:
        e,o,r = todo.pop()
        if (e,o,r) in reached:
            continue
        reached.add((e,o,r))
        even_ready = (e + (o if mode == "shared" else 0) >= 48)
        odd_ready = (o + (r if mode == "two" else 0) >= 48)
        reusable = (o+r >= 64 if mode == "two" else r >= 16)
        if (even_ready and e<48) or (odd_ready and o<48) or (reusable and (e,o,r) != (48,48,16)):
            return "early"
        if reusable:
            assert e == o == 48 and r == 16
            continue
        edges = []
        if e < 48:
            edges.append((e+1,o,r))
        if o < 48 and (mode != "alias" or reusable):
            edges.append((e,o+1,r))
        if even_ready and odd_ready and r < 16 and mode != "poll_first":
            edges.append((e,o,r+1))
        if not edges:
            return "stuck"
        todo.extend(edges)
    return len(reached)

assert explore("shared") == "early"
assert explore("alias") == explore("poll_first") == "stuck"
states = explore("two")
assert states == explore("three") == 49*49+16
# For every prefix, check exact cumulative targets including odd tails.
even = odd = releases = 0
for v in range(10296):
    j = v//2
    if v%2 == 0:
        assert odd == 64*j and releases == 16*j
        even += 48
        assert even == 48*(j+1)
    else:
        odd += 48
        assert odd == 64*j+48 and even == 48*(j+1)
        odd += 16
        releases += 16
    assert releases == 16*((v+1)//2) and max(even,odd) < 2**32
print(checked, "sector checks,", states, "credit states,", v+1, "prefixes")
```

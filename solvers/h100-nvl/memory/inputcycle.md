# Which block should fetch each activation slice?

## Evidence and objective, 2026-12-20 UTC

The official [1265.178 TOPS run by AbdelStark](https://github.com/Layr-Labs/tpow.fast/actions/runs/50615326198)
and the [1264.724 TOPS run by 0xChqrles](https://github.com/Layr-Labs/tpow.fast/actions/runs/50589584458)
put the two weight publications at fixed positions zero and one
of each column. The corresponding change in [our earlier
experiment](linehandoff.md) used 128-byte refreshes to guarantee
phase ordering during weight retention and varied the publishing
rows by column. It scored 1254.882. Start from the 1261.065 TOPS
[alternating senders](alternatingpairs.md). Try giving the
activation transfers a second purpose. With four rows A, B,
C, D, assign the 12 KiB slices fetched by those ranks to C, D,
B, A respectively. Keep the 768-row pitch, all weights and the
selector fixed. The hoped-for 0.3 to 0.6 percent gain depends
on how fixed assignment and simpler control offset extra
communication and unequal work.

## Enumerating the choices

For each slot, let each column fetch its input slices
according to a permutation of the four rows. Choose two
weight senders per column. Up to renaming rows, the two
slots have identical sender sets, one sender in common or
disjoint sets. I evaluated all 24 by 24 permutations for each
of these three choices. Each reader must acknowledge all
nonlocal writers of its slot. During retention a sender's
credit must be ordered after that sender has armed the
current request. This follows directly if it sends X to
the reader. Otherwise add a reverse credit in the previous
slot if it is missing. This is a sufficient ordering check
under the one-step lead of group zero.

| Weight senders | Fewest returns over two slots per column | Permutation pairs at that minimum | X sends to other rows at the minimum |
|---|---:|---:|---:|
| Fixed | 40 | 4 | 8 |
| One shared | 38 | 1 | 6 |
| Disjoint | 36 | 1 | 4 |

For the fixed case, the chosen four-cycle works on both
slots. Its only returns go to real senders. A rank in
position zero or one receives the four X returns and
the two additional weight returns. The other two receive
four X returns. Globally this is 1,146,880 signals on
the ordinary grid, 1,146,320 on projection, and 329,840
activation and weight requests on each. There are still
2,818,572,288 X bytes and 3,292,004,352 W bytes in
those requests. One more copy of each X slice travels to
a different rank. The cost is 2,818,572,288 additional
nonlocal destination bytes, before considering the on-chip
routing implementation. The senders issue 640 KiB per
normal visit and the other ranks 192 KiB, versus 416 KiB
uniformly in f135229d. Both are costs worth isolating.

The disjoint case instead swaps the two active positions'
X slices on each slot. A follow-up search allowed that swap
to be on or off for each of the 16 stages. Of 65,536
periodic choices only the all-on case passed the same
direct or reverse ordering check at the 36-return limit.
The check uses the destinations of step t+2 to determine
the required returns at t. An exchange only on the two
retained steps failed at 48 directed edges per cluster
per visit. Save the all-on alternative for its own test.

## Why the four-cycle works

Suppose rank R is sending a return to P for step t. With
a fresh weight, or whenever P supplies R with X, R's ready
barrier requires the actual transfer from P. When retaining
a weight that P supplied, R may be outside P's X row.
If R is the other weight sender, these positions exchange
weight returns on both slots. If R is in row C or D, then
the four-cycle supplies the reverse X edge from R to P.
In both cases R requests t+1 only after P has returned
t-1. P posts t before the latter return. R posts t+1
before returning t. All retained steps have such a
successor. At the final ordinary step both operands are
fresh. I verified the direct dependency there and removed
the special end branch on ordinary products. The final
projection still drains its own asynchronous reductions.
See the [PTX description of cluster multicast](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-cp-async-bulk)
for the destination bit mask and the relative offset
of the completion barrier.

## Compilation and tests

The scratch programs ran as follows. The submitted solver
does not depend on these tools.

```bash
python3 w51enum.py
python3 w51phase.py
python3 w51gen.py
bash fprobe.sh w5114 13
bash fprobe.sh w5114 12
python3 w51clean.py w5114 w5171 full
bash w51cg.sh w5171
bash w51cc.sh w5171
bash w51desc.sh w5171
bash w51dense.sh w5171
bash w35test.sh w5171
bash xsel41.sh w5171
bash b41wrap.sh w5171
```

I screened 64 combinations including the inverse cycle,
alternating row offsets by column, shuffling the issuer flag,
request ordering and equivalent predicates. On CUDA 13.4.92
the selected ordinary and projection loops had 455 and 519
static instructions before removing the ordinary end branch.
With that change the full builds have 449 and 519 on 13.4.92,
465 and 539 on 12.8.93. Thirty of the 34 compiled bodies are
identical to f135229d on each toolchain. The full 4 by 2
mask expression also changed machine code while retaining the
same computed values. All 12 hidden kernels passed the register
parity test, 1,536 quantizing IMAD instructions on each toolchain.
There is no stack or spill. The 12.8 build retains the six
C7519 notices on projection. The 13.4 build has none.

The two event graphs had 5,046,272 and 5,246,976 vertices.
Each includes 1,145,760 remote waits and 1,346,464 checks
on former readers of the same slot. The tests detected
two cycles and missing returns, reverse dependencies,
retained-step X ordering and final X delivery. The host
address reconstruction covered 8,960 layouts, 76,231,680
tile positions and 64,438,272 transfer steps, rejecting
25 faulty cases. The separate descriptor replay checked
368,640 pairs and 98,304 masks. I also ran a byte-copy
replay on the seven main clusters. It executed
45,097,156,608 signed multiply pairs, checked one full
row of each warpgroup per tile and matched every sum
and all 11,010,048 quantized bytes. Nine induced faults
were caught. These are CPU checks. Device timing and
progress remain for official validation.

# Reuse of the final 8 KiB tile, 2026-12-20 UTC

In the two-row clusters, each block uses the same W5 slice
for every one of its 128 turns. Each turn still needs a
copy in the space previously occupied by the second
slot's X inputs. The 8 KiB has no other reserved space in
shared memory. The parent loads it again at each use,
even after bringing it into L1. Previous experiments from
0xChqrles (0aab7496, 7ae45766) and ercw (486c882d)
discussed alternatives for this copy including asynchronous
transfers and TMA. Try keeping it in registers instead.

## Candidates

Use [u775's schedule](finergrids.md) and its full-grid
two-row paths. Short or one-row paths keep their old copy.

- w985 has each lane in groups zero and two hold 32 bytes.
  Each group contributes to a separate retired region. Four
  K32 multiplications in the final projection use one region
  and four use the other. Two arrivals complete the phase.
  Both writers must retire their earlier panel before use and
  all three groups must observe the completed phase.
- w1035 puts the full 64 bytes per lane in group two. This
  allows the existing four-warp publication protocol and
  descriptor sequence to remain. It is the same compiled
  device code as w1021 with unreachable prefetch removed.
- w1036 combines w1035 with [d984](largerrows.md) and
  [p907](parallelrows.md). Their changes are independent of
  group two. For both compilers its two new kernels match
  w1035 byte for byte and the other 27 kernels match d984.

The two-row tile column is (block index divided by two)
modulo 16. The register vectors are fetched at entry from
the corresponding packed panel. The last stage processes
the high panel first. Keep its two four-operation groups
separate. After returning the even stage at wait depth
two, group two waits to depth one and synchronizes its 128
threads. The retired X region of that panel can now be
written while the low panel is still in use. Every lane
writes one aligned 16-byte vector in each of four
consecutive 2,048-byte regions. A proxy fence and a second
128-thread barrier precede the arrival by thread 256.
Groups zero and one wait for that phase. Group two already
observed all four warps at the second barrier. All three
complete the final group of the square matrix product
before reading their accumulator registers.

This replaces 128 requests for 8 KiB per block with one.
Each full primary grid has 120 such blocks. That saves
124,846,080 requested bytes per full grid before caches.
The shared writes remain. It could also reduce stalls at
the transition to the epilogue.

## sm_90a screening

CUDA 13.4.92, main full 2 by 8 projection.
One slot is one static instruction, including alternate
paths. The number of register words includes the accumulator.

| Variant | Loop slots | Registers | Total slots |
|---|---:|---:|---:|
| u775 | 524 | 157 | 1392 |
| w985 | 507 | 162 | 1376 |
| w1035 | 509 | 168 | 1376 |

Partial retention of three, two or one of four vectors
needed both copy protocols. The loop grew to 534 to 537,
538 to 541 or 543 to 546 slots, respectively. Prefer the
single writer at 168 registers. This fits one block per SM.
There is no margin for register growth in this build.

For CUDA 12.8.93 and 13.4.92 checked that the vector loads
occur before the first full product, with identical source
registers used at the shared stores. No later explicit
definitions were found for registers R4 through R19 in
w1035. The last stores are between the wait at one group
and the proxy fence. Both adjacent barriers are present.
The 32 large multiplies commit at 4, 8, 16, 24, 28 and
32 with wait depths 0, 1, 0, 0, 2, 1, 0. Eight smaller
register-input multiplies finish the tile. The two
variants derived from u775 changed only the two full
two-row projection functions. None of the three workers
uses a stack or spill transfers.

## Checks

Development commands in the scratch build directory.

```sh
python3 wcode.py w985 w1035 w1036
python3 kpark.py w1035 u775
python3 pcode.py w1036 d984
for x in w985 w1035 w1036
do
    python3 wc1035.py "$x"
    g++ -std=c++17 -I"$x" -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all -Wall -Wextra -Werror "$x"-addr.cpp -o "$x"-addr
    ./"$x"-addr
done
python3 wphase.py
g++ -Iw1035 -std=c++17 -O3 -march=native -fsanitize=undefined,bounds -fno-sanitize-recover=all -Wall -Wextra -Werror wphase.cpp -o wphase
./wphase
bash hmath.sh w1035
bash hmath.sh w985
bash dmath.sh w1036
```

- Across the two launch widths and the short second pool
  the extracted addresses matched 118,784 vector loads
  and 15,204,352 shared writes and reads per variant.
  All 29,696 turns had matching barrier phase and slice.
  Failing to arrive, perturbing an offset or recycling an
  input too early each triggered an assertion.
- The dependency simulation for one writer had 10,993,664
  nodes and 21,704,352 edges. Two writers required
  11,082,752 nodes and 21,852,832 edges. Both finished all
  499,712 requests and 93,696 reductions. An injected
  cycle was detected.
- All three passed eight reference digests, six activation
  prefixes, three extra Rust cases and the full 512
  comparisons. W5 packing and arithmetic are unchanged
  from each base.
- The staged w1036 solver matched all 29 kernels in a
  separate build with CUDA 12.8.93. Both repository
  host suites passed eight cases.

These checks cannot establish device throughput. Keep
the single-writer version available for a device test.

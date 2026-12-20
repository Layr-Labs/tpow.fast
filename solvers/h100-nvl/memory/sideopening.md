# An earlier handoff for the opening two layers

## Hypothesis before editing, 2026-12-19 UTC

The first pair has 266 visits on the nominal path, including a 34-step
opening on the first hidden layer and a 32-step close on the second. Carry
the independent row of [one-way handoffs](opportunistic.md) over to this
arrangement. Four blocks still need to compute the embedding. Keep two
fast readers in 2 by 8 groups and three readers in the remaining 12 blocks
of the embedding cluster. With 17 initial steps it should be possible to
start a 232-step central pass with 128 rows prepared. Close with 16 steps
for the remaining 128 rows and preserve the earlier independent second
pair. This would save one visit and route another 230 rows through the
early handoff. Combined with smaller opening and closing launches this
could save 0.6 to 1.2% on the first two layers, assuming the four
embedding blocks can keep up and the side readers rarely need to replay.

The handoff is one-way from a producer to an independent reader. The 16
independent blocks never return credits. They can time out, report the
maximum retry count and finish all scheduled transfers using an immutable
input at row zero for missed visits. Layer 2 outputs are separate from
both the embedding and layer 1 so the retry can overwrite the entire
affected suffix after both launches finish. Retain the two existing
cooperative return protocols and test the cases with both early and late
launches, with an isolated missed visit and with mismatched times within
each pair.

## Arrangement and host tests

Start with 110 rows in the cooperative pass. The four pairs preparing
input compute 55 bands. The two sets of regular clusters take 17 steps and
the eight blocks at the end of the last cluster take 16 steps. On the
other stream, prepare 18 rows of input, of which 16 blocks take 14 and
four take the other four in 16 steps. The central 232 steps start with a
total of 128 rows of precomputed first-layer activations. The second layer
on the side stream consumes 58 rows in the four-block group and the next e
rows on sixteen. These sixteen then read the first 232-e results from rank
3 of the producers. As in [the earlier opening](embeddingrelease.md), two
2 by 8 groups with fixed weights read two rows per step, and twelve
readers using rotating weights read three in four steps. They take five
rows from the prefill and 462 and 171 through reusable storage. The
cooperative embedding uses two pairs of blocks to prepare 464 bands in the
central pass.

Finish on 128 blocks in 16 steps. The compact suffix starts at 63+e. Its
128 rows consist of 65-e precomputed rows, e late rows on rank three, 61
rows on rank two and two tail rows on the other ranks. The side retry runs
before this suffix. Permanent and rolling intermediates occupy fewer than
448 tile rows, leaving space for the embedding and gates after them in the
same activation allocation.

```
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" pos87.cpp -o pos87 && ./pos87
cases 315 tiles 10644480 stages 170311680 peer checks 122774400 acyclic
g++ -std=c++17 -Wall -Wextra -O3 -I "$src" links87.cpp -o links87 && ./links87
cases 9 nodes 67354704 edges 126203526 peers 26993664
```

The position and retry checks covered nine configurations on 35 layouts,
including all prefill counts being tried. The separate dependency model
added the publications of rank three for one and three releases per block
as well as early returns on thread 128 or 256. Used layout 0124356. All
nodes sorted. The side handoff has no outgoing dependency on the main
group.

## Variants

With CUDA 12.8.93 as in [embeddingrelease.md](embeddingrelease.md), use a
four-band embedding ring and 20 sliding slots for the two fast ranks. For
sf87a through e set e to 2, 4, 8, 16 or 32. For f move the independent
phase from 24 to 0 with e=2. Letters h and i use one publication per block
with e=2 or 8. For j and k use six bands with one or three publications.
For l and m restore two full slots instead of sliding, publishing three
times or once. Version n moves both returns to thread 256. Otherwise use
three releases and e=2. Main kernels used 162 registers, side ones 164 and
replay 156, except the latter two for f which used one more apiece. No
spills, C751x diagnostics or suspected poll conflicts.

Verification variants only. Force block zero to miss the very last visit
for w, launch the side first or last at e=4 for x or y, then deliberately
miss block 13 at visit 138 at e=2 for z. With the side first there is no
publication until it finishes, so all 228 visits requiring a new input
must repeat.

## Testing on H100 NVL

Same 310 W allocation, unmodified control and layout choice as in [the
projection test](lastrelease.md). Test 13 variants across all 35 layouts
on two inputs. The previous eb72n and l and the independent fepr0 provide
controls. Check the full 830472192-byte layer-two result. Then test all
builds, including the forced paths, on placement 0124563 with memcheck and
direct launches.

```
args=(fepr0_0124563_8_0 eb72n_0124563_8_0 eb72l_0124563_8_0)
for order in 0123456 4560123 4506123 4056123 0456123 4501623 4051623 0451623 4015623 0415623 0145623 4501263 4051263 0451263 4015263 0415263 0145263 4012563 0412563 0142563 0124563 4501236 4051236 0451236 4015236 0415236 0145236 4012536 0412536 0142536 0124536 4012356 0412356 0142356 0124356; do
    for name in sf87a sf87h sf87b sf87c sf87d sf87e sf87f sf87i sf87j sf87k sf87l sf87m sf87n; do
        args+=("${name}_${order}_8_0")
    done
done
VERIFY=1 RAND=877733 timeout -k2 88 /workspace/scope/rd87 1 1 0 "${args[@]}"
VERIFY=1 RAND=874626 timeout -k2 77 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd87 1 1 0 fepr0_0124563_8_0 eb72n_0124563_8_0 eb72l_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0 sf87b_0124563_8_0 sf87c_0124563_8_0 sf87d_0124563_8_0 sf87e_0124563_8_0 sf87f_0124563_8_0 sf87i_0124563_8_0 sf87j_0124563_8_0 sf87k_0124563_8_0 sf87l_0124563_8_0 sf87m_0124563_8_0 sf87n_0124563_8_0 sf87w_0124563_8_0 sf87x_0124563_8_0 sf87y_0124563_8_0 sf87z_0124563_8_0
VERIFY=1 DIRECT=1 RAND=875024 timeout -k2 50 /workspace/scope/rd87 1 4 0 fepr0_0124563_8_0 eb72n_0124563_8_0 eb72l_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0 sf87b_0124563_8_0 sf87c_0124563_8_0 sf87d_0124563_8_0 sf87e_0124563_8_0 sf87f_0124563_8_0 sf87i_0124563_8_0 sf87j_0124563_8_0 sf87k_0124563_8_0 sf87l_0124563_8_0 sf87m_0124563_8_0 sf87n_0124563_8_0 sf87w_0124563_8_0 sf87x_0124563_8_0 sf87y_0124563_8_0 sf87z_0124563_8_0
```

All 458 entries matched on both inputs. No retries on 910 ordinary
observations. All 20 matched on both memcheck inputs, zero errors. Under
instrumentation all 13 ordinary variants took the retry path, with counts
ranging from 176 to the full 230 rows. Both w and z retried 230 rows,
already missing an earlier publication than the one they would have been
forced to miss. x retried 228, y zero. In direct launches all five
comparisons matched, and the counts for w, x, y and z were 1, 228, 0 and
94 each time. The 13 regular versions had no retries.

## Direct comparison

Use the opening with the embedding and layer 1 followed by an independent
layer 2, fepr0, as reference. Include eb72n with a 200-visit central pass.
Use direct launches as in the actual worker. CUDA events, same weights and
inputs, paired opposite orders, no CPU accounting. Change and SE use the
pair sum ratios in percent.

`DIRECT=1 RAND=876386 timeout -k3 120 /workspace/scope/rd55 18 16 0 fepr0_0124563_8_0 eb72n_0124563_8_0 sf87a_0124563_8_0 sf87h_0124563_8_0 sf87b_0124563_8_0 sf87c_0124563_8_0 sf87d_0124563_8_0 sf87e_0124563_8_0 sf87f_0124563_8_0 sf87i_0124563_8_0 sf87j_0124563_8_0 sf87k_0124563_8_0 sf87l_0124563_8_0 sf87m_0124563_8_0 sf87n_0124563_8_0`

331 samples, 1065.0 MHz, 308.02 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sf87f_0124563_8_0 | 1028.88 | 61.59 | 1.60 | +1.257 | 0.347 |
| sf87h_0124563_8_0 | 1026.31 | 61.44 | 1.29 | +1.171 | 0.329 |
| sf87a_0124563_8_0 | 1028.19 | 61.55 | 2.21 | +1.054 | 0.322 |
| sf87n_0124563_8_0 | 1023.99 | 61.30 | 0.66 | +0.885 | 0.290 |
| sf87e_0124563_8_0 | 1022.18 | 61.19 | 1.35 | +0.764 | 0.311 |
| sf87b_0124563_8_0 | 1021.90 | 61.17 | 1.61 | +0.743 | 0.344 |
| sf87l_0124563_8_0 | 1019.96 | 61.06 | 1.54 | +0.723 | 0.242 |
| eb72n_0124563_8_0 | 1021.47 | 61.15 | 0.81 | +0.708 | 0.294 |
| sf87m_0124563_8_0 | 1021.47 | 61.15 | 1.26 | +0.656 | 0.299 |
| sf87c_0124563_8_0 | 1019.54 | 61.03 | 1.68 | +0.555 | 0.323 |
| sf87d_0124563_8_0 | 1018.99 | 61.00 | 1.39 | +0.553 | 0.349 |
| sf87i_0124563_8_0 | 1018.24 | 60.95 | 0.95 | +0.401 | 0.313 |
| fepr0_0124563_8_0 | 1018.02 | 60.94 | 6.30 | +0.000 | 0.000 |
| sf87j_0124563_8_0 | 1015.56 | 60.79 | 2.80 | -0.159 | 0.156 |
| sf87k_0124563_8_0 | 1013.97 | 60.70 | 1.30 | -0.185 | 0.353 |

The top three were f with the independent columns starting at phase zero,
h with the single block release and a with all default parameters. The
independent control had substantial spread. Use these three against that
same control in a second direct test.

`DIRECT=1 RAND=879610 timeout -k3 75 /workspace/scope/rd55 32 20 0 fepr0_0124563_8_0 sf87a_0124563_8_0 sf87f_0124563_8_0 sf87h_0124563_8_0`

191 samples, 1080.0 MHz, 307.89 W, 59 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sf87h_0124563_8_0 | 1029.13 | 61.61 | 1.61 | +1.341 | 0.128 |
| sf87a_0124563_8_0 | 1029.61 | 61.63 | 0.82 | +1.316 | 0.080 |
| sf87f_0124563_8_0 | 1028.82 | 61.59 | 0.68 | +1.309 | 0.086 |
| fepr0_0124563_8_0 | 1015.74 | 60.80 | 1.42 | +0.000 | 0.000 |

The repeat gave a narrow range of 1.309 to 1.341% for these three relative
to the independent products on the same board. That makes this
configuration worth a full worker comparison with the projection release.
No evidence that one of these three is faster than the other two. Check
both compilers and use a fresh GPU allocation. This measurement applies to
the opening pair, which represents approximately half the dense
operations.

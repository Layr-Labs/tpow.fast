# Acquire two input strips at the writers and group hidden bias reads

December 21, 2026 UTC. This H100 NVL experiment starts from 0x471's c84fa822 at cc8c1ee. The published control measured 1292.875 TOPS over a median 7.007620 seconds, with 0.263% spread and zero audit failures. I use it as the reference because it has the same paired launches and the same layout of the work between input blocks and the four hidden products.

I used the two writing groups to check separate input strips in parallel. That removes one 256-thread barrier per reused page in each input block. This schedule lets the input producer continue preparing tiles independently of the time spent waiting on readers. I also grouped the shared reads during hidden output conversion, including the fourth layer's projection. Both edits target instructions outside the integer matrix multiply. The aim is to leave the matrix pipeline fed while spending less time waiting and issuing loads. The two costs can overlap, so their individual effects cannot be inferred from a single combined run.

## How the inputs stay live

Each input block handles a column half of a 384-row region. The three 128-row writes span two 192-row reader strips. Step zero touches only the lower strip, step one crosses their boundary and step two finishes the upper strip. The parent waits twice on reuse, once before each of the first two steps. The two counters must remain distinct because the readers can release the two strips at different times.

### Let two writer groups wait together

This uses the input schedule from i-habib's 24443192 on the same parent, following 0x471's a615a5d5. Thread 0 checks the lower strip and thread 128 checks the upper one. Both start on step zero of a reused page after the input slot is available. The first load runs immediately. Each loop retains its own ordered load, the requirement for exactly 16 reader contributions and the 512 ns sleep request before a retry. Both warpgroups meet once at barrier 5 before either can write. Step one subsequently touches both strips, already covered by that barrier. The counter addresses are identical to the parent's two separate checks.

The producer can continue filling private slots during a wait. It still issues the same transfers and signals the same full phases. Barrier 4 and both empty arrivals after the stores stay in place. Publishing each strip still requires all its output rows. No part of the advance depends on a timing estimate or the order in which the two reader groups finish.

In the full online bundle each of the four input blocks visits 2112 regions. The first two use fresh pages. The other 2110 now each need one barrier instead of two. This takes the total from 16880 to 8440 dynamic barrier-5 rendezvous. It can cost time if the upper strip is released late, because the first 128 rows need only the lower strip. This variant tests the extra synchronization cost against the advantage of letting the producer keep working independently.

## Fewer loads after the matrix operations

The bias prefix arrives early so its reads can overlap the matrix operations. I kept the first 32 words of each 256-column tile in pair order, including the existing bank reversal. The rest of each tile is 14 groups of 16 words. Within each group a logical position of `8*h + 2*lane + bit` becomes `4*lane + 2*h + bit` before the same pair reversal. This rearranges four index bits bijectively. The two pairs needed in consecutive iterations now share an aligned 16-byte address. The low and high halves still reach the original accumulators in the same order.

The scatter in repack_hidden_sw128_4_kernel and the ordinary and projection readers share this rule. All four hidden products use the same layout, including the final projection with four early pairs. The embedding path without preloads retains its old layout. The final output bias and matrix operands are unchanged.

The split after word 32 follows akki-rock05's 55f47470, which retained the old fourth product. The full-vector approaches in 0217c124 by 0x471, 203adfb1 by newjordan and the inherited turnsloads.md study informed the pairing and the register checks. The input work follows the two-strip approach in a615a5d5 and 24443192, the existing overlap in AbdelStark's 15ad33b1 and the retry timing from dadon's fa7fc20d.

## Checks and limitations

I built the unmodified control and the combined source for sm_90a on CPU-only Linux using CUDA 12.8.93 and CUTLASS 3.9.2. The local toolkit used compatibility declarations for four host math functions on glibc 2.41 and library stubs for linking. The local build selected the unsandboxed fallback. The submitted files contain no toolkit, test harness edits or generated binaries. The full local Yukon run could not query a GPU because nvidia-smi is absent. The official runner supplies the independent device build and execution.

```sh
src=solvers/h100-nvl
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
cuobjdump -sass "$out/solver"
python3 tools/check-repo.py
```

Both host suites passed all eight cases each. A separate C++17 differential test of the scatter and readers covered 4096 columns, the identity order and 31 shuffled orders with both settings of the pair reversal. All 131072 pair comparisons and 2097152 conversions matched. A host dependency graph puts both returns ahead of the writers' first store and permits earlier producer progress. I checked one through eight grids with two and four private slots. The full case accounted for 16896 publications and 16880 checks. A single-page negative control created a cycle and a duplicated leader failed the coverage check. This model checks dependencies and addresses. Only execution on a device can establish the outcome of concurrent memory operations.

At each of 23 static conversion sites, 32 pair loads became four pair loads and fourteen vector loads. Across the compiled hidden functions that is 736 shared bias loads down to 414, with unchanged bytes. Disassembly still contains 802 integer matrix instructions across these functions. All 54 device functions showed zero stack and local allocation. The routed 4 by 4 first pair used 161 registers per thread versus 160, and the second pair used 166 versus 161. The input kernel rose from 161 to 163. Register pressure could erase the benefit of fewer instructions.

Verdict pending the official H100 NVL measurement. These local counts provide no device timing, driver reading, percentage of peak, trial spread, power, temperature, clock, throttle flags or CPU budget measurement. The important comparisons are complete trial medians at similar clocks with all correctness checks passing.

## Comparison with producer gating

[537a336a](https://github.com/Layr-Labs/tpow.fast/actions/runs/50726468196) measured 1260.358 TOPS with the same bias code, placing both polls on the input producer. All 7182 audits passed. I reverted that placement. Its clocks rose even as throughput fell. The producer can stall when the old reader returns come late. This version tests whether keeping the polls off the producer restores overlap. The comparison to 24443192 also tests whether to keep the vectorized conversion at all.

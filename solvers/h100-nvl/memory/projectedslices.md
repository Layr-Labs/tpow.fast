# Column assignment for projection rows, 2026-12-20 UTC

## Motivation

The full [alternating-pair run](slottedweightsresult.md)
scored 1261.065 TOPS. Its three warpgroups each own
64 of a block's 192 rows. At the end of the last
hidden product, the first warp in each group issues
one unsigned reduction of 8 KiB to the partial sums.
Sixteen columns contribute to the same set of rows.

If the groups performing the same work in different
blocks are aligned in time, their requests can meet at
one destination. Rotate ownership by column in the
projection to spread those potential conflicts. There
is no change in byte count. The hypothesis was a
0.5 to 2 percent saving on that product, around 0.12
to 0.5 percent on the job. A simple failure mode is
that all three groups arrive together, so that the
permutation makes no difference. A second risk is a
cost for using different X addresses in a group.

## Search

Consider cyclic shifts of the physical groups in each
of 16 columns. Apply them to the main and middle
full grids. There are two types of four-row band.
In one we control all 16 columns, in the other the
last two fall to the unchanged side grid. The final
side-only rows also keep their old schedule.

Score equal-destination pairs for each physical
warpgroup. The lower bound over a row is 35 from
counts 6, 5, 5, compared to 120 in the parent.
For any aligned four consecutive columns, one pair
is unavoidable. Filter to assignments that meet the
latter bound on both bands. There are 36 choices
for each of the first three groups of four and ten
for the last, for 466560 candidates. Of those,
124416 also meet the row bound in both bands.
Break ties by total pairs across sliding windows
of widths 2, 3, 5, 6, 7 and 8, then matches between
corresponding positions of the aligned groups and
then lexicographic order. The selected sequence is
1,2,0 repeated five times followed by 1. Its window
and matching-position costs are 345 and 4.
These are placement costs, not throughput estimates.

## Implementation and rejection criteria

Store the shifts in the low-to-high two-bit fields of
0x49249249. Check the helper at compile time for all
48 inputs. Use it once per block position and group,
before the tile loop. All visits of a full four-row
block use the same output column. A physical group
uses its assigned piece in the X descriptor for both
halves of every step and the corresponding address
for the global reduction. Use the original group
number in the local staging area and its issue warp.

The final step reads the high half first. After the
first group of instructions retires, physical group
two can reuse its own high X region for the 8 KiB
projection weights. Both the writer and all three
descriptors must follow the new owner. Keeping that
address fixed could clobber live inputs. The first
half of the slot is used for the sums only after
the main tensor reads are complete. All barriers,
reductions and completion waits follow the parent.

An initial 48 device compilations tested alternate
shifts, expression forms, broadcasts and location
of the projection source. Forty passed the initial
compiler filter. Another 48 with the selected shifts
gave 35 clean builds and 13 failures of the spill or
diagnostic screen. I cross-compiled 28 in the 4 by 2
grid as well. Choose the shortest main repeated body
with a short middle body. CUDA 13.4.92 gives 529 and
522 instructions, versus 528 and 519 in the parent.
The register counts are 161 and 158. With 12.8.93
the counts are 165 and 158. The other 32 kernel
bodies match in each comparison. All 34 functions
have zero stack and local usage in both builds.

## CPU cross-checks

* Check the actual slice and address expressions on
  1122 regular and portable schedules, including the
  35 compact assignments. Cover 28355616 transfers,
  1772226 slots and 6144 register positions. Shuffle
  the contributions and compare all resulting words
  against an independent unsigned sum over columns.
  There were 207618048 contributions. Eight deliberate
  defects failed the checks.
* Check both operand descriptors for both halves,
  with 283115520 pairs and 98304 mask checks. Check
  the projection copy and read pattern at all three
  locations, 7680 descriptors and 7864320 byte checks.
  The four corrupted controls failed.
* Recheck producer and consumer order for full
  112-block grids across 2048 steps. The projection
  graph has 5246976 vertices and 9258816 edges. The
  ordinary graph has 5046272 vertices and 8915760
  edges. Each has 1217664 reuse checks. The copy
  schedule check spans 8960 layouts, 76231680 positions
  and 64438272 requests.
* Verify the warm selector, graph arguments and page
  bounds. Replay 811008 host schedules with 2433024
  bundles and 55148544 grid launches. Both eight-case
  host suites and the separate 512-output CPU check
  passed. The prepared CUDA 12.8.93 build matched all
  34 development kernel bodies.

These tests do not measure throughput or execute the
asynchronous protocol on an H100. There is no GPU on
the development machine. Keep the parent separately
for comparison with the official run.

# Starting the ordinary output while the last tensor group finishes

20 December 2026 UTC. This is a compilation and CPU study after
f135229d (1261.065 TOPS) and ca0f92e9 (1258.851 TOPS).
The side-only experiment passed validation and lost on time.
I returned to f135229d for the next comparison. Only the three
full ordinary products change.

## Why revisit the output conversion?

In 2d229a97, replacing individual moves by pairs cut the
instruction count and the score fell to 1244.687 TOPS.
The wide integer operations competed with the 128 IMADs.
In the full main kernel, the sum of the four low stall bits
of the instruction control words after the inner loop through
the visit branch rose from 465 to 607. For the part after
the last store it rose from 100 to 259. These sums are only
a static scheduling heuristic. They omit load latency,
dynamic waits and warp selection. I used actual dataflow
and these sums together to screen a different approach.

The public 1f71862c, b3b59f7d and a0e44d7f workers use a
register to supply the common offset in the hot kernel.
Our control already emits immediate constants there.
I tested a shared register in the compiler sweep, then
retained immediates. The first pair loads in 84da8b30 and
b3b59f7d, the earlier work in campaign.md, and our
four-word bias layout in turnsloads.md suggested fetching
only the first four words while the last group is in flight.
This preserves the 16 vector loads and takes the first
shared read off the final conversion path.

## Candidate selection

I screened 104 single-kernel arrangements of exact moves
and logical instructions, 96 layouts for early loads and
address formation and 103 further masks for choosing the
instruction per destination. I compiled 72 combinations
across the three complete ordinary worker shapes. Of those,
57 passed screening in CUDA 13.4.92, including spill,
tensor serialization, load, store and quantization operand
checks. I also compiled eight triples with CUDA 12.8.93.
The selection penalized growth in the four-step inner loop
and compared the worst of all three shapes as well as a sum
that weights the main grid twice. The final clean source
was compiled again. These comparisons do not predict a
measured speedup.

| Shape | Four K steps | End of visit | Instructions before first conversion | Static spacing sum | Registers |
|---|---|---|---|---|---|
| 4 by 4 | 465 to 462 | 405 to 390 | 19 to 1 | 465 to 411 | 168 |
| 4 by 2 | 454 to 476 | 409 to 393 | 27 to 1 | 479 to 417 | 166 |
| 1 by 2 | 574 to 573 | 403 to 394 | 31 to 3 | 458 to 416 | 164 |

Counts are for local CUDA 13.4.92 builds, from the inner
loop back edge to the outer loop branch for the end of
the visit. On CUDA 12.8.93, the new spacing sums are
428, 416 and 417. The larger inner body in the middle
grid and the extra registers in the main group can still
cost more than we save. Each compiler preserved 31 of
34 kernels byte for byte. No stack or spills. All 1536
quantization operand pairs across twelve workers used
opposite register parity under each compiler.

## Invariants and independent checks

The full four-row column and low three tile-row bits are
invariant. Advancing eight tiles adds 64 activation
panel strides. The side path retains its per-visit panel
and row calculation. Only the thread offset is invariant.
At t = 15 all three groups reach the vector load. In
particular, the third group skips only even iterations.
The dedicated bias banks sit above both staging regions.
On the four-row grid the first ready barrier includes the
bias. On the side grid the new bank is populated with
request 2, and the next column change uses the other bank.
No accumulator is read before the final wait. All reset
instructions still produce 0x00140000. The selected
eight-bit mask 0x6c uses a logical selection in four
positions and an exact move in four.

A bounds-checked CPU translation of the actual store code
covered both full four-row routes, the middle and all
side blocks, for 31232 tile visits. It checked 95944704
vector addresses and 1535115264 bytes of output against
a separate expression for the panel, swizzle, channel,
bias and high byte. It checked the corresponding next
accumulator words and all 256 bias fills. All eight
introduced errors were caught. A separate disassembly
reader tracked the 128 input positions through bias
offsets, IMADs and byte permutations to all eight relative
store addresses and checked the reset registers at exit.
It caught seven mutations in each affected kernel with
each compiler. These tests complement the transfer and
release checks. They do not execute device barriers.

Commands for the local test copies included
`bash m45store.sh m4899`, `bash m45math.sh m4899`,
`python3 m45verify.py v13/m4899-art/asm v12/m4899-art/asm`,
`python3 m45generalrank.py 13 m45generalcases m45extras`
and `python3 l38parity.py m4899`. Both normal host
suites passed eight units each. The dense CPU calculation
matched all 512 public outputs, eight smaller cases,
six activation prefixes and three additional Rust cases.
The production host scheduling tests included 811008
schedules and 55148544 grid launches. The transfer replay
covered 8960 layouts, 76231680 outputs and 64438272
requests. The selector replay checked 35 routes, 210
timing cases and 2566 injected call failures.

Verdict pending device measurement. This host uses GCC
13.3 and has no GPU or driver. Score, percentage of peak,
clock, temperature, spread, power, throttling and CPU
utilization are unavailable locally. The package uses
CUTLASS 3.9.2, sm_90a and no benchmark overrides.

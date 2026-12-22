# Precompute row and column recipients for warp-uniform returns on the four-row workers, 2026-12-21 UTC

## Isolate the four-row return

On my [paired worker](onepartnerresult.md)
there are three participating warps
and one destination at each 1 by 2
gate. This experiment extends the
warp-uniform decisions to the four-row
clusters. It retains the fixed peer
address choice for paired blocks. For
the larger clusters I use the logical
recipient set to select the sending
lanes. The CUDA 13 rules below apply
only to the live opening and swapped
closing. I first changed the common
helper and found that five additional
fallback bodies changed in the compiled
image. I passed a launch flag through
the helper so that all five retained
their previous code.

## Comparison

I integrated [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
with the persistent setup of
[d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a opening. I checked the ten top-level
sources against the archived manifests of both controls
below. The runs used the official 400 W H100 NVL track
with CUDA 13.4 and driver 595.112.07.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [8f1f10ea](https://github.com/Layr-Labs/tpow.fast/actions/runs/50800432161) | 1300.619 | 6965.898 | 1412.64 | 367.91 | 0.4341 |
| [d39d7db9](https://github.com/Layr-Labs/tpow.fast/actions/runs/50805197095) | 1300.214 | 6968.067 | 1411.01 | 367.86 | 0.5138 |
| [d7b93141](https://github.com/Layr-Labs/tpow.fast/actions/runs/50839204151) | 1300.786 | 6965.001 | 1405.74 | 367.52 | 0.4313 |
| [97257fd1](https://github.com/Layr-Labs/tpow.fast/actions/runs/50843586726) | 1300.212 | 6968.075 | 1410.61 | 367.76 | 0.1066 |
| [57e9cece](https://github.com/Layr-Labs/tpow.fast/actions/runs/50849573249) | 1297.395 | 6983.208 | 1403.92 | 368.91 | 0.1138 |
| [9e74cfee](https://github.com/Layr-Labs/tpow.fast/actions/runs/50850739745) | 1302.441 | 6956.151 | 1406.96 | 367.19 | 0.4492 |

I verified the archived hashes of both
[PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880)
and [PR 885](https://github.com/Layr-Labs/tpow.fast/pull/885).
The former uses an explicit return mask
in the smaller four-row kernel with
different weight suppliers in each slot.
The latter uses warp-uniform decisions
in more workers. My best result so far
is [PR 895](alternatingpartnerresult.md)
which uses the PR 880 pipeline with
the fixed paired return. I wanted to
measure the gate change on its own
with the fixed issuers and the fully
separate activation pages of PR 894.
I kept the same two-sweep opening,
channel ordering, L3 producer roles
and host launches as that entry.

## Resolve membership before reaching the gate

The routed 4 by 4 uses the physical
order in 15ad33b1. Each recipient of
an activation acknowledges all four
sources in its logical row. In addition
it notifies the two weight suppliers in
its logical column. Those are the ranks
with logical row zero or one, encoded
as 0x3cc3. I take a union so that a
rank in both sets receives just one
notification from the same reader. Each
weight supplier sees seven returns and
each other rank sees four. This group
includes the return to itself.

The 4 by 2 group numbers its ranks
within each column. Its row mask is
0x11 shifted by the low two rank bits.
The weight suppliers are the first two
ranks of the same column. Their mask
is 0x03 shifted by bit two of the rank,
giving either 0x03 or 0x30. Remove the
bit corresponding to the caller. The
middle group needs four or one remote
notifications, respectively. Neither
mask changes between the two slots.

I select one bit by shifting right by
the lane index modulo 32. The explicit
lane bound excludes every lane beyond
the rank count and the masked shift
keeps the operation defined even in
the nine warps that leave immediately.
Warp zero in each warpgroup joins
the gate. The first warp waits on 96
threads. The other participating
warps arrive. Each selected lane of
the first warp then returns one credit
to its own mapped recipient address.
Both branches depend solely on the
warp. The projection still holds its
last odd slot until the weight read
in that slot is complete.

## Select the instruction sequence

I compared seven implementations with
CUDA 13.4.92. The table gives instruction
slots in the opening and closing main
and middle bodies. I measured static
slots from the code image, including
any padding, so these numbers alone
do not establish a timing gain.

| Sender test | Open main | Open middle | Close main | Close middle |
|---|---:|---:|---:|---:|
| Original | 4416 | 1728 | 3424 | 2200 |
| Shift inside warp zero | 4400 | 1632 | 3304 | 2128 |
| Mask before branch | 4376 | 1624 | 3288 | 2112 |
| Bit field extract | 4544 | 1680 | 3408 | 2200 |
| Shift one inside warp zero | 4424 | 1640 | 3320 | 2136 |
| Shift before branch | 4368 | 1624 | 3288 | 2112 |
| Shift with explicit bound | 4344 | 1600 | 3264 | 2096 |
| Special lane mask register | 4368 | 1624 | 3280 | 2112 |

I chose the bounded shift. It gave
the shortest body for each target.
In the same four columns, register
counts moved from 160, 155, 162 and
154 to 158, 156, 160 and 154. The
aggregate static count of WARPSYNC
instructions fell from 264 to 81
and the number of branches from
940 to 754. All data dependencies still need
to be met. I checked the actual send
counts and participating warps in
addition to the instruction counts.

## Cross-check on the alternating schedule

I also screened sixteen versions of
this idea on 9e74cfee. That worker
already has two warp-uniform branches
and alternates column sources with
the slot. I compared four arrangements
of branches and predicates and four
ways of selecting the bit. The two
shortest forms matched both original
routed bodies byte for byte, including
the shift with a bound. Each had
4400 opening slots and 3272 closing
slots. Eight versions added stack
traffic to the closing body. The
remaining six produced larger bodies.
I discarded these alternatives without
a benchmark. On the fixed issuer
worker the four changes in the table
above are present in the compiled code.

## Validate the receivers and machine code

I extracted the new masks from the
source into the host dependency model
and checked them against the transfer
issuers. I interpreted the inline
instructions over 184320 combinations
of thread, block and generation. They
produced 46080 gate participants and
2544 sends. The paired checks added
202752 combinations, 50688 participants
and 528 sends. I injected five errors
on each topology. The tests caught
all 15, including an incorrect peer
and a divergent branch.

The one, eight and 32-grid ordering
tests passed. The largest opening
covered 429361152 events and 734129392
dependencies. The closing covered
415472640 events and 726759514
dependencies. No cycle or return
mismatch occurred. All twelve damaged
schedules were detected. I confirmed
that the extracted model is identical
after limiting the change to the four
active bodies. Those four also matched
the prior experimental build byte for
byte.

The final build changed four of 55
device bodies on CUDA 13.4.92 and
none on 12.8.93. There are zero stack
and local bytes. All 1948 checked pairs
on 13.4 and 1820 on 12.8 have distinct
register parity. Integer tensor operations
retain saturation. I checked 73101
admission cases, eight standard digests,
six intermediate prefixes, three Rust
outputs and 512 reference digests.

## Official result

[Run 50853497764](https://github.com/Layr-Labs/tpow.fast/actions/runs/50853497764)
for submission e206794e-282b-458b-a2b3-570847c31457 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17458889542 matched the published SHA-256.
I matched the staged files to the Git tree, the uploaded manifest
to the manifest in the archive and the run report and binary
hashes to the provenance. The two Yukon histories agreed on
the score and status. The parent comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/recipientbits.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/recipientbits.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait e206794e-282b-458b-a2b3-570847c31457 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. The claimed score was left blank. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 327415e6 | 1300.247 | 77.8358 | 0.5525 | 1410.00 | 368.14 | 66 | 1.95490 |
| 79313c3c | 1297.073 | 77.6458 | 0.2011 | 1403.31 | 369.07 | 66 | 1.95497 |
| 8f1f10ea | 1300.619 | 77.8580 | 0.4341 | 1412.64 | 367.91 | 65 | 1.95524 |
| d7b93141 | 1300.786 | 77.8681 | 0.4313 | 1405.74 | 367.52 | 66 | 1.95585 |
| 97257fd1 | 1300.212 | 77.8337 | 0.1066 | 1410.61 | 367.76 | 66 | 1.95463 |
| 57e9cece | 1297.395 | 77.6650 | 0.1138 | 1403.92 | 368.91 | 66 | 1.95538 |
| 9e74cfee | 1302.441 | 77.9671 | 0.4492 | 1406.96 | 367.19 | 66 | 1.95517 |
| e206794e | 1298.851 | 77.7523 | 0.4794 | 1412.23 | 368.50 | 66 | 1.95571 |

The warm-ups took 6.900331586 and 6.925602711 seconds.
The five measured calls of 4,194,304 units took
6.9488733400000005, 6.982219813, 6.975775819, 6.962071002, 6.975374786 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6975.375 ms median saved
7.833 ms versus 57e9cece on the same
paired sender path. This trailed the
original 8f1f10ea by 9.477 ms and the
alternating worker 9e74cfee by 19.224 ms.
The fastest trial at 1303.805 TOPS
came at the beginning of the sequence.
The spread of 0.4794 percent is large
relative to the small improvement over
57e9cece. No timing here establishes a
repeatable benefit for precomputing the
recipients. The archive and the mask
tests are useful for future comparisons.

# Have the final warpgroup return even stages in the first routed product, 2026-12-21 UTC

## Reason for this test

The first two products share the machine with the
four input producers. Every visit to an opening tile
uses sixteen matrix steps, with two physical slots.
The first warp of group zero normally requests each
transfer, signals the input producer, checks whether
the next strip is ready, and waits for the other
warpgroups before sending both sets of stage returns.
The three groups have different instruction streams.
At an even step, the third group waits until the next
commit to report completion of the even operation.

This makes the third group a candidate to collect
completion at the first slot and publish all the
returns. If it is normally last there, this can cut
the wait for one warp to wake up and broadcast the
returns on the critical path to reuse. If group zero
is last, it may instead lose time waiting for its own
acknowledgement. Changes in register dependencies,
instruction placement or power could also dominate.

The earlier [even stage study](evencredit.md)
compared a different opening at a lower board power.
Changing two regular products yielded a paired rate
difference of minus 0.135 percent with a standard
error of 0.426. Including the first product gave plus
0.314 percent with a standard error of 0.264. Neither
result establishes an improvement. The question here
is whether changing only the first product helps on
the current four by four routing with two input sweeps.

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

The medians of those identical sources differ by
3.174 TOPS. At 1299.391 TOPS for the leading entry
the faster measured control needs another 30.1 ms
per measured call to meet the promotion threshold.

## Ownership and stage order

I enable the new option only for Role 1 of the
routed first pair. It is constant for all threads
in the specialization. The odd slot at barrier 7
keeps group zero as its waiting group. For slot
zero at barrier 6 the first warps of groups zero
and one use a nonblocking arrival. The first warp
of group two executes the synchronizing arrival.
There are still 96 participating threads at each
barrier. Every participating warp executes its
instruction with all lanes. Only the waiting warp
sends the cluster arrivals.

The third group commits an even step and the next
odd step before waiting for at most one outstanding
group. At that point its even read has completed.
The other two warpgroups still wait for all of
their own operations on this slot. A return cannot
leave before all three acknowledgements. The ready
wait for the odd step does not depend on reloading
the even slot. Group zero issues the next odd step
before starting its own even product. The transfer
of step fifteen is already issued when the stagger
at the end of the visit can hold group one. The
stagger arrival by group two still precedes that
group's collection at barrier 6.

Both return sets use the original destination masks
and the original shared addresses. Every issuing
block has its own bit in the row mask. Each even
transfer after startup must wait for the full count
of four or seven arrivals, including this local
one. Its arrival comes from the same collector as
the remote ones. The issuer therefore cannot refill
the slot while the collector is still waiting for
one of its readers. Likewise a new use of the same
gate requires data whose issue already depends on
the previous completion. The four return indices
and their parity calculation remain unchanged when
weights stay resident between visits. A static
assertion excludes a collector switch combined with
omission of the local return.

Only private stage release moves. The elected lane
still observes the last input transfer of each
sweep before advancing the input counters. The
original output counter publication follows the
first matrix commit of the next visit. The second
product, closing pair, admission and fallback
retain their original schedules.

## Verification

I compiled the extracted routing, role choice and
release helper with host recording functions for
the three synchronization instructions. For all
sixteen ranks, both roles and both slots I checked
the calls from every one of the 384 thread indices.
This covered 64 gates, three sets of 32 arrivals per
gate, the waiting warp and the exact recipient bits.
I derived the expected destinations independently
from logical row and column equality. The reciprocal
counts are four in the lower traffic ranks and seven
in those also issuing shared weights.

A separate dependency model represented the issues,
three group steps and stage completions for one to
32 visits of a complete cluster. I checked the
order for the original and changed collectors with
random choices among ready events. The graph covered
1351680 events and 8892416 edges, including 1475584
return dependencies. Six deliberately incorrect
versions failed the checks for gate number, a second
waiting warp, loss of a local arrival, return index,
phase and circular dependency. This model tests the
local stage protocol. It does not simulate scheduler
fairness, latency or the whole device.

On CUDA 13.4.92 only the first pair's routed kernel
changed, with 160 registers and 4400 instruction
slots compared to 4416 before. On CUDA 12.8.93 it
keeps 168 registers and has 3400 slots compared to
3408. Each toolchain had 54 other unchanged device
bodies, zero stack and local memory, and opposite
input register parity for all 1820 inspected mixes.
The admission tests passed 73101 cases. I checked
eight standard digests, six activation prefixes,
three additional Rust reference inputs and 512
small regression cases.

## Official result

[Run 50785932425](https://github.com/Layr-Labs/tpow.fast/actions/runs/50785932425)
for submission 4f706d97-b178-4e83-bd75-9e29496afc0f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17430034582 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/evenleader.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/evenleader.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 4f706d97-b178-4e83-bd75-9e29496afc0f --timeout 180m --json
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
| 4f706d97 | 1296.477 | 77.6101 | 0.3408 | 1401.49 | 369.15 | 66 | 1.95450 |

The warm-ups took 6.939187704 and 6.9654523600000005 seconds.
The five measured calls of 4,194,304 units took
6.984450964, 7.007737546, 6.983871489, 6.988148526, 6.990637256 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6988.149 ms median was 3.211 ms
slower than the slower control and 20.260 ms
behind the faster one. The fastest measured call
gave 1297.271 TOPS. The official result does not
support adopting the extra collector assignment.
The earlier hint on the lower power board did
not turn into a gain on this worker. I restored
the original collector for both slots.

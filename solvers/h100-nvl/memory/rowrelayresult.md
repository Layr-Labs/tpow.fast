# Share the published row count across columns of a cluster, 2026-12-20 UTC

## Sharing one publication count

In 66d5e713, at 1272.455 TOPS, a writer posts its
contribution to the row after all three groups
finish their previous stores. The 16 writers for
a fixed row share a single word. Each of the 16
readers separately acquires that word. Within a
4 by 4 cluster, four of those readers are in the
same row and use the same value at the same time.
A 4 by 2 cluster has two such readers per row.

I kept the twelve files from that run and edited
only layer_flow.cuh. The experiment keeps the
original counters, polling bound, fixed senders
from 8c9ed119, visit ranges from 79f96615, reader
return by thread 128 from 69e0378f and projection
layout from 114c2f42. The held word uses the region
from fd36bad4. The 1272.659 TOPS of a08f90e7 was
too close to the parent for a reliable inference
about the starting value, so I retained 0x140000.

## Assignment

In each cluster row pick the column given by the
row number modulo the number of columns. This puts
the four leaders on the diagonal of a square.
The elected issuer of a leader block performs the
original acquire poll on the global publication
count. The entire first warp participates in a
vote on its result and a warp synchronization.
Lanes one through three each notify one peer by a
release arrival in that peer's shared memory. Only
lane one participates in the 4 by 2 case. The peer
rank is the local rank XOR four times the sending
lane number. The same row receives each signal
exactly once, with no self signal.

Only the elected issuer of a follower waits for
the phase, using cluster acquire semantics. All
issuers retain the global proxy fence before the
async transfers. I use an eight-byte gate in the
second bias bank and a separate word next to it.
Fixed readers only use the first bias bank.
The single-row blocks still use both bias banks
and their original per-block wait. They never
refer to this gate. No new shared bytes or launch
attributes are required.

I checked the release and wait ordering against
the [PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#parallel-synchronization-and-communication-instructions-mbarrier).
Initialization is before the cluster rendezvous.
The initial acquisition is before stage zero.
Every following acquisition is at step fourteen
of the preceding visit. There is one notification
per follower per visit. If follower B has not
observed its phase, B cannot issue the activation
slice for step zero. The leader requires that
multicast at step zero. It cannot reach step
fourteen to send a second notification until
after B has observed the first one. This also
prevents an early overwrite of the extra word.

## Timeout behavior

If the leader misses a publication, the issuer
stores the original reader displacement of 32
tile rows. Each participating lane also writes
that displacement in its peer's extra word before
the release arrival. A follower reads that word
after its acquire and sets the local displacement
it uses for its own requests. The extra word starts
at zero. No later success can change it back.
Only the issuer changes its own live address.
The separate incoming word allows the signal to
arrive while an older input is still being read.
The writer and reader fallback regions stay
disjoint. The host can replay the entire bundle.

## Traffic and compilation

A full opening pair has 131640 publication checks,
including startup. Of those, 49680 stay global and
81960 use peer barriers. In the closing pair
33288 stay global and 98352 use peer barriers.
The counts include the side readers and do not
assume how many attempts a global poll takes.
This does not change the number of row returns.

In a first version the same thread sent three
arrivals in sequence. The CUDA 13.4 square reader
showed three separate memory barrier sequences.
I rebuilt using three lanes of one warp. The
disassembly now has one sequence at each call
site. For both CUDA 12.8 and 13.4 I checked the
shared gate initialization, both waits, the
acquires and reads of the separate word, the
vote, the conditional remote store, its memory
barrier, the arrival and the async proxy fence.
The checks cover the three kernels with relays.
Both builds retain 41 device bodies, 36 unchanged.
All paired bodies are free of spills. They keep
the 320 large matrix instructions, 1280 operand
parities and 640 held accumulator destinations.

## Schedule and payload checks

The extended dependency graphs have 104147076
vertices per pair and 177946634 and 178761162
edges. I checked the path from observation of a
signal to the next use of its phase through the
stage zero arrival and the leader's work on steps
zero through fourteen. The two graphs had 81920
and 98304 such paths. Both drained without cycles.

In 1080 separate queue traces, 295 drained normally
and 785 exercised recovery. All 19473696 notices
were observed. There were 7254865 notifications of
failure and 7254951 observations of the persistent
offset, including later successes. Ten deliberately
faulty schedules or checks failed. The route tests
covered 540672 tiles, 8650752 issue positions and
1073272 retained panel pairs. The output replay
checked 830472192 writes. The independent arithmetic
test covered 17024 tiles, 53552873472 scalar hidden
products, 13074432 quantized bytes, 104595456
projection products and 25536 outputs. It caught
all fifteen mutations. Both host objects passed
19 scheduling cases each. The CPU replay matched
512 reference digests.

## Official result

[Run 50666562733](https://github.com/Layr-Labs/tpow.fast/actions/runs/50666562733)
for submission 25b2a757-bb04-40c7-8c6a-b93e86ac52c1 completed on
NVIDIA H100 NVL with driver 595.112.07. Both Yukon
histories agreed on the trial status and score. After
the public archive mirror recovered, I verified the
published SHA-256 of archive 17382311760, compared
the 271 staged files to the Git tree and the official
manifest, and matched the run report and binary hashes
to the recorded provenance. The runner reported CUDA
build cuda_13.4.r13.4/compiler.38855100_0.
The comparison uses separate seeds.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
du -sb "$src"
python3 tools/check-repo.py
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowrelay.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/rowrelay.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 25b2a757-bb04-40c7-8c6a-b93e86ac52c1 --timeout 180m --json
```

Commands ran from a separate staging checkout. The variable
`$r` names its experiment directory, including the references,
a fresh request ID and a build directory outside the submitted
tree. No measured score was claimed. The two host tests passed
eight units each and the local sandbox build used CUDA 12.8.93.

| Worker | TOPS | Peak % | Spread % | MHz | W | Max °C | Max CPU cores |
|---|---:|---:|---:|---:|---:|---:|---:|
| 84da8b30 | 1259.162 | 75.3764 | 0.5950 | 1385.00 | 353.72 | 65 | 1.97492 |
| 25b2a757 | 1267.467 | 75.8735 | 0.3475 | 1400.44 | 354.80 | 66 | 1.97535 |

The warm-ups took 7.096946057 and 7.128706578 seconds.
The five measured calls of 4,194,304 units took
7.150929668, 7.168690252, 7.143792423, 7.14703221, 7.148098209 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

Yukon rejected the run on speed. At 1267.467 TOPS it was 4.988 TOPS below 66d5e713. Even sharing 180312 input notifications did not compensate for the cost of the new synchronization in this run. The measured clock was also lower. Discard both the serial and the warp forms of the relay for now.

# Request the fixed bias with the first transfer in all four routed layers, 2026-12-21 UTC

## Hypothesis

I inspected the active two-slot loops of
my [PR 915](https://github.com/Layr-Labs/tpow.fast/pull/915)
after checking its five official trials.
Extra paths for the first transfer appear
inside the native code at the tile turn.
They cost instructions and register space
even when the guarded transfer is skipped.
My aim is to shorten the instruction path
between the final commits and the start
of the next visit. The comparison target
is 13.748 ms off 6951.537 ms for the
1305.887955 TOPS gate, or about 0.20
percent over both halves.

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
| [693ba1e5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50866178773) | 1303.305 | 6951.537 | 1413.65 | 366.97 | 0.5085 |
| [edd7e3dc](https://github.com/Layr-Labs/tpow.fast/actions/runs/50870218341) | 1303.227 | 6951.955 | 1415.27 | 366.97 | 0.7134 |
| [262ec355](https://github.com/Layr-Labs/tpow.fast/actions/runs/50875508617) | 1303.541 | 6950.283 | 1412.23 | 367.12 | 0.5282 |

## Isolate the first request

Each issuing thread calls the same routine
from three places. The prologue requests
step zero of the first visit if there is
work. Steps zero through fourteen request
the next step of that visit. Only the last
step can request step zero again. It does
so only when another visit exists.

I marked the prologue call explicitly.
On later requests for step zero there
must be a return to wait for, the weight
pair is already present and the initial
publication was already observed. Keeping
that reasoning local to the routine lets
the compiler specialize it even when it
cannot infer that the visit index stays
within bounds. The index never exceeds
8447 in the live opening or 8193 in the
regular closing. For steps one through
fifteen the original tests of weight
reuse and stage availability remain
in place.

L1 and L2 retain their initial waits
for two and forty-eight arrivals. L3
retains the wait on the previous reader
group and the deferred arrival before
the final step. L4 retains its initial
acquire of forty-eight, the return after
the shared prefix and the acquire at
step fourteen before another visit.
All four changes apply only to routed
sixteen-block clusters on CUDA 13 or
newer.

## Schedule the bias at step zero

An older fixed-column strategy in
18db5df6 loaded the folded bias only
during startup. The routed worker already
fetches it once per block in the third
step of the first visit. The bytes are
already minimal. I want to eliminate the
code that decides whether to fetch them
inside the loop.

The prologue now adds the single 1024-byte
bias copy to its ordinary activation and
weight copies. In the first visit the
barrier expects 115712 bytes at step zero
and 114688 at step two. Previously the
counts were 114688 and 115712. All other
transaction counts are unchanged. Both
steps address the same physical slot
and different barrier phases. The bias
bank at byte 229440 lies beyond both
slots and their barriers. It lasts until
the block exits. The block never changes
output columns or selects another bank.
The shared read for the final conversion
follows the waits for both steps. No
supplemental block is affected.

I tested this change separately for L3 and L4,
then combined both with the opening. I also tried
recomputing the full transaction size
instead of adding the bias length in the
prologue. Both combined forms generated
the same slot counts and register
use. I kept the simpler addition.

## Full binary comparison

I compared three full CUDA 13.4.92 builds.
These counts include branches and padding.
They cannot establish running time.

| Version | Opening slots | Closing slots | Opening registers | Closing registers | Static branches across both |
|---|---:|---:|---:|---:|---:|
| Parent | 4400 | 3272 | 159 | 168 | 523 |
| First request marked | 4312 | 3240 | 158 | 168 | 513 |
| Bias with first request | 4288 | 3208 | 158 | 166 | 509 |

From the last wide matrix instruction
of L4 step fourteen to the first of
step fifteen I count 127 intervening
slots in the original and 90 here.
The static branch count in that interval
falls from nineteen to thirteen.

The candidate preserves the other 55 of
57 bodies. CUDA 12.8.93 matches all 57.
Neither build allocates a local frame.
All integer matrix instructions retain
saturation and the checked 1948 and 1820
multiply pairs use opposite register parity.

The register changes extend through the
projection, so I decoded its operands from
the native code. I checked the location
of the W5 receipt, the 32 bias pairs,
all 128 multiplies, the packed byte order
and the 32 register words and descriptors
consumed by eight matrix instructions.
The symbolic outputs matched PR 915.
Six mutations of this check failed as
intended.

## Transfer and ordering tests

I rebuilt the issue loops as host code.
I used the request sites and the transfer
calculations from the solver, logging the
arguments to waits and transfers. I compared
them with the original routines, adjusting
only the two bias events just described. Separate
expectations check phase, address, byte
count, bias bank, the initial acquire and
the two retained weight panels at each
slot. The tests run with bounds and
undefined behavior checks.

| Routines | Visits | K256 requests | Opening acquires | Faults detected |
|---|---:|---:|---:|---:|
| L4 | 11351040 | 181616640 | 2688 | 17 of 17 |
| L1, L2, L3 | 33116160 | 529858560 | 5120 | 20 of 20 |

The cases cover zero through 32 grids,
the routed four-row groups, controls
without specialization and smaller
paths. I checked the L4 edit separately,
then checked that adding L1 through L3
left the L4 edits intact. The regular
L4 paths reuse 21632000 weight pairs.
For L1 through L3 the count is 66216960.
Extra faults included omitting the new
bias bytes, duplicating the bias copy and
changing the destination bank. Total bytes,
activation and weight requests, waits and
return ordering matched throughout.

The model of the paired return checked
202752 thread cases and detected all
five injected errors. The model of
admission passed 73101 cases. I ran two
independent reference calculations, each
matching 512 digests, eight standard
inputs, six intermediate prefixes and
three additional Rust digests. The second
calculation used the pooled order on
sixteen distance matrices.

The dependency graph and the shuffled
panel test match the previously verified
versions byte for byte. The largest graphs
cover 429361152 opening nodes and 415472640
closing nodes. The fifteen faulty schedules
were detected. I checked the transfer byte
counts separately as described above.
A full timing run is required to determine
the effect of these instruction changes.

## Official result

[Run 50888067060](https://github.com/Layr-Labs/tpow.fast/actions/runs/50888067060)
for submission 2dbba9cc-3981-48c6-aa43-109bb4a03e77 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17474658377 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/openingbias.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/openingbias.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 2dbba9cc-3981-48c6-aa43-109bb4a03e77 --timeout 180m --json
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
| 30455fe6 | 1301.666 | 77.9207 | 0.4328 | 1413.45 | 367.69 | 66 | 1.95456 |
| 693ba1e5 | 1303.305 | 78.0189 | 0.5085 | 1413.65 | 366.97 | 65 | 1.95507 |
| edd7e3dc | 1303.227 | 78.0142 | 0.7134 | 1415.27 | 366.97 | 65 | 1.95446 |
| 262ec355 | 1303.541 | 78.0330 | 0.5282 | 1412.23 | 367.12 | 65 | 1.95532 |
| 96c1e59e | 1301.104 | 77.8871 | 0.0739 | 1407.16 | 367.89 | 66 | 1.95592 |
| 2dbba9cc | 1298.801 | 77.7493 | 0.3004 | 1406.15 | 368.77 | 66 | 1.95470 |

The warm-ups took 6.932417163 and 6.956751454 seconds.
The five measured calls of 4,194,304 units took
6.972935394, 6.993936007, 6.973003967, 6.975644078, 6.978941733 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The shorter routines did not improve
the measured median. The 6975.644 ms
median was 24.107 ms slower than the
parent. Even the fastest trial missed
the promoted 1299.391 mark. Relative
to 693ba1e5 the reported median clock
was 7.50 MHz lower and power 1.80 W
higher. A smaller register count or
shorter static path alone cannot
predict a win in this workload.

I reverted the early copy. I will
test the shared-memory return protocol
with the original timing of the fixed
bias to keep the changes separate.

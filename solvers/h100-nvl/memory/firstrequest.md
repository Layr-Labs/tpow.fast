# Separate the first transfer from later tile turns in the four routed layers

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
fifteen all original visit and stage
tests remain in place.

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

## Code generation

I screened nine forms of the L4 change
and nine related changes covering L1
through L3. I then compared the following
full CUDA 13.4.92 binaries. Slot counts
include branches and padding. The counts
of bulk copies and global loads below are
static instructions in the kernel.

| Version | Opening slots | Closing slots | Opening registers | Closing registers | Bulk copies | LDG |
|---|---:|---:|---:|---:|---:|---:|
| Parent | 4400 | 3272 | 159 | 168 | 81 | 19 |
| L4 only | 4400 | 3264 | 159 | 168 | 80 | 17 |
| All four | 4312 | 3240 | 158 | 168 | 77 | 15 |

From the last wide matrix instruction
of L4 step fourteen to the first of
step fifteen I count 127 intervening
slots in the original and 91 here.
The static branch count in that interval
falls from nineteen to thirteen. Both
versions have three shared phase tests.

The full candidate preserves the other
55 of 57 bodies. CUDA 12.8.93 matches
all 57. Neither build allocates a local
frame. All integer matrix instructions
retain saturation and the checked 1948
and 1820 multiply pairs use opposite
register parity.

## Transfer and ordering tests

I rebuilt the issue loops as host code.
I used the request sites and the transfer
calculations from the solver, logging the
arguments to waits and transfers. I compared
them with the original routines. Separate
expectations check phase, address, byte
count, bias bank, the initial acquire and
the two retained weight panels at each
slot. The tests run with bounds and
undefined behavior checks.

| Routines | Visits | K256 requests | Opening acquires | Faults detected |
|---|---:|---:|---:|---:|
| L4 | 11351040 | 181616640 | 2688 | 12 of 12 |
| L1, L2, L3 | 33116160 | 529858560 | 5120 | 15 of 15 |

The cases cover zero through 32 grids,
the routed four-row groups, controls
without specialization and smaller
paths. I checked the L4 edit separately,
then checked that adding L1 through L3
left the L4 edits intact. The regular
L4 paths reuse 21632000 weight pairs.
For L1 through L3 the count is 66216960.
No payload transfers, credits, phases
or waits were added or eliminated on
any reachable path by the prologue
specialization.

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
were detected. Only a full timing run can
show whether fewer static instructions
shorten the critical path.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 57 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```

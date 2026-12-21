# Have one input producer check each local slot before reuse

## Test on the live input path

Four blocks produce the initial activations in
two pairs during the first two hidden products.
In each block two warpgroups read a local ring
and the third produces the source rows. Each
turn visits three tiles of 128 rows, first to
generate 2048 channels and then to finish the
other 2048 channels. Each producer writes 4096
bytes to its own block and 4096 to the other.
Reusing a source slot requires both readers to
finish with the earlier contents.

The earlier b11b008f profile measured up to
about 18 ms of spare time for these blocks in
an 8-grid bundle. Both the schedule and the
work carried by the producers have changed
since that measurement. The 15ad33b1 schedule
uses the producer group to complete the previous
bundle. The 1b1a026a opening shortened the wait
for the initial channels. The profile therefore
suggests where to try a small energy saving
and gives no present-day guarantee of slack.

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

The spread between the medians is 3.174 TOPS.
A promotion over 1299.391 requires about 30.1 ms
less than the faster of these two medians. I
would expect a very small effect from a change
to four blocks during one of the two pairs. The
test is to see if the change is worth keeping
as part of a larger improvement. Sharing a check
costs a barrier on every reuse even when the
first probe succeeds. A slow check can delay
the whole producer group and its next output.

## One check per block

The original code has all 128 producer threads
test their local slot. It includes a YIELD in
the retry path on CUDA 13. The earlier a8b70da8
work also studied a 64 ns delay after a failed
probe. Here just thread 256 probes immediately
and uses the delay only on a retry. The other
threads meet it at named barrier 6. This change
applies only to the live producer. The ordinary
launch retains the old wait on every lane.

There is a separate check on the global output
space before either group of channels may be
written. I keep the two checks and the original
32 reader returns per output half. The experiment
202772e1 with coupled checks reached 1164.879
TOPS. I also retain the two sweeps in place of
the four studied in f2bb9f58. This separates
the decision about local reuse from decisions
about when to publish or consume each output.

## Order of reads and writes

The eight slots require no initial wait. For
step s at least eight the slot is s modulo 8.
The parity to wait for is bit three of s with
its low Boolean value inverted. This is the
parity of the preceding visit eight steps back.
Each empty barrier starts with count two. After
the second pass over that slot, thread zero in
each of the two blocks makes a local and a peer
arrival after the 256 readers have synchronized.
Both local producers therefore see the same
two required completions. Neither of the two
blocks can use a single arrival to clear its
own slot.

Thread 256 has to finish a successful try-wait
before it arrives at barrier 6. The barrier has
exactly 128 participants, threads 256 through
383. All of them follow the same decision to
reuse and all reach that barrier before their
first write. A subsequent phase cannot collect
a reader return before publication of this new
input. This provides the successful wait required
between phases by the [PTX mbarrier rules](https://docs.nvidia.com/cuda/parallel-thread-execution/#parallel-synchronization-and-communication-instructions-mbarrier).
The original proxy fence and barrier 3 still
precede the local publication. The 4096-byte
peer transfer count, reader barrier 4, credit
barrier 5 and deferred completion barrier 8
retain their original roles.

## Checks

I ran the extracted slot and phase expressions
for both blocks of both pairs over all bundle
lengths from 1 to 32. The host model varied
the producer order and retry counts. It checked
1672704 producer steps, 3345408 consumer passes,
1671680 leader acquisitions and 213975040
barrier participations. It also checked the
ordinary four-slot case. All six injected errors
were detected, including a wrong leader and
a missing participant. I ran this test with
undefined behavior and bounds checks enabled.

I added the leader step to the dependency graph
between both final reads and the subsequent
producer write. Checks on one and eight grids
found no mismatches or cycles in either pair.
The eight-grid opening had 107492352 nodes and
183556304 edges. The closing had 104045568 nodes
and 181708378 edges. Thirteen injected faults
were caught, including reversing an edge of the
new wait. These are models of the required
ordering. Only the device run exercises the
asynchronous instructions themselves.

## Native inspection

Only hidden_pipe_front_side changed among the
55 compiled bodies with either toolkit. CUDA
13.4.92 went from 8064 to 8088 instruction
slots and CUDA 12.8.93 from 8544 to 8560.
Both still use 162 registers. I checked the
comparison with 256, the try-wait with empty
barrier base 196672, the conditional skip over
NANOSLEEP 0x40 on success and the join on
barrier 6 with count 128. No local or stack
allocation appeared. All 1820 inspected mixes
per compiler have opposite input register parity.

Admission checks covered 73101 cases. Eight
standard digests, six activation prefixes, three
additional Rust digests and 512 small regression
inputs agreed.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 55 bodies.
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

# Give regular layer three inputs normal eviction priority in the main and middle clusters

## Which accesses to keep longer

The third product consumes the second product's result
in strips of 768 rows. A complete strip of 4096 channels
is 3 MiB. The three large L3 clusters each read the
entire strip. A middle cluster does so as well. Each
regular side pair takes one quarter of it. The five
requests for a given input region are useful at different
times if one of those groups is ahead of the others.

The control uses an evict-first hint for all of those
regular activation requests. It already gives the
supplemental reader ordinary priority until the last
pass over a small strip. It also gives the output of L3
ordinary priority while the fourth product consumes it.
This raises the question of what happens to activation
lines that the regular L3 side blocks will need a little
later than their peers.

I tested a four-step prefetch from the middle cluster
in 9dda1e93. It passed the checks but the median clock
was only 1400.88 MHz and the throughput was below both
controls. That change made additional requests. Here
the original demand instructions supply all the data.
I give the main and middle requests normal priority.
The 1 by 2 pairs keep their existing hint. They tend
to finish later in the earlier traces, although there
is no guarantee about the order of actual requests.

A public [combination in PR 768](https://github.com/Layr-Labs/tpow.fast/pull/768)
by dadon (3cecc8e3) tried plain transfers for this purpose.
It measured 1294.647 TOPS with several other changes,
including different side transfers and weight setup.
I isolated the priority and retained an explicit policy
operand so the instruction schedule could stay fixed.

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
| [9dda1e93](https://github.com/Layr-Labs/tpow.fast/actions/runs/50773586741) | 1295.371 | 6994.115 | 1400.88 | 369.65 | 0.1880 |

The faster of the two runs with identical sources
requires a further 30.1 ms per measured call to clear a
0.5 percent promotion from 1299.391. The older measurements
in e0037b79 show 85.052 ms for the regular side readers
and 81.294 ms for the middle group in an eight-grid
closing launch. If the side blocks are still setting the
pace, the timing difference is worth investigating.
This comparison does not imply a cache miss count.
Preserving more input can also put pressure on weights
or the output ring, or leave timing unchanged if requests
are already served from L2.

## Scope of the code change

In the issue_l3 helper of hidden_pipe_l34, only the M=4
activation branch changes. It creates a fractional L2
policy for normal eviction with fraction 1.0 in place
of the policy for early eviction. Both calls supply the
same optional cache operand to the cluster multicast.
The [PTX cache policy description](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#data-movement-and-conversion-instructions-createpolicy)
treats this priority as a performance hint. The transfer
still arrives on the same transaction barrier. No cache
line is discarded, and the code relies on the existing
memory ordering for every activation and row return.

Each logical row of a large cluster has four senders.
They split each of the two 192 by 128 panels in half.
Each sender transfers 12288 bytes to all four columns
at its row. In the 4 by 2 cluster two ranks per row
each transfer a complete 24576-byte panel. Every
destination receives 49152 activation bytes. Weight
requests retain their existing evict-last policy.
The output stores, L4 activation reads, W5 transfer
and final projection are unmodified. The live opening,
host assistance, launch admission checks, digest and
recovery code are unchanged.

## Binary check

I compared removing the cache operand with retaining
it and changing its value. On CUDA 13.4.92, removing
it altered the sizes of both kernels. The explicit
policy allows a narrower experiment. In each complete
image only four bits of the device instruction streams
changed. The four changes are single-bit substitutions
of 0x160 for 0x120 in uniform register immediates.
Each of the two kernels has two substitutions. I
compared the full encodings including control fields,
then compared the disassembly and resource counts.
The other 53 device bodies matched exactly.

| Toolchain | Kernel | Registers | Slots | Changed slots, zero based |
|---|---|---:|---:|---|
| 13.4.92 | 4 by 4 | 162 | 3424 | 163, 308 |
| 13.4.92 | 4 by 2 | 154 | 2200 | 125, 176 |
| 12.8.93 | 4 by 4 | 163 | 3144 | 172, 313 |
| 12.8.93 | 4 by 2 | 158 | 1648 | 130, 297 |

All 55 bodies had zero stack and local storage. All 1820
checked conversion multiplies kept their distinct source
register parity.

## Address check

I extracted the routing, panel selection and activation
source and shared offsets into a host test. For a full
32-grid launch it checked all 8194 regular visits,
including the two additional visits. The three main
clusters and the middle cluster issued 7341824 modeled
requests for a total of 103104380928 bytes before
multicast replication. Each 12 KiB region of a strip
was covered once per group. Six injected errors were
detected, including a 32-bit truncation of the global
offset. This checks addresses and coverage without
predicting hardware cache hits.

The admission model passed 73101 cases. Eight standard
digests, six activation prefixes, three more Rust
reference inputs and 512 small regression inputs matched.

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

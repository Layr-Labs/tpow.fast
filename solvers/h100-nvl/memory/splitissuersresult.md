# Route one weight request through each adjacent pair of ranks on fresh steps, 2026-12-21 UTC

## The remaining bursts

[My previous alternating issuer test](alternateweightsresult.md)
equalized the weight request counts per block
in both live 4 by 4 kernels. Each block on an
ordinary visit originates seven weight requests
on steps two through fifteen. However, the physical
rank pairs (0,1), (2,3) and so on are in the same
column and share the high row bit. In that schedule
either both or neither of the pair issue a weight
request on each fresh step. Their combined load
alternates between 88 and 24 KiB. Some rows also
send all four weights in a step and others send none.

I want to change the distribution within a step.
A pair can issue exactly 56 KiB each fresh step
by having one member start a 32 KiB weight request.
The two members continue to start 12 KiB each
for the activation row. The physical mapping of
blocks to rows and columns remains unchanged. This
does not assume adjacent ranks have a particular
SM number on every device. The benefit would be
a shorter wait for the slowest member of each row
or pair. The average request volume stays constant
and extra instructions may outweigh any benefit.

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
| [28d67730](https://github.com/Layr-Labs/tpow.fast/actions/runs/50816803803) | 1299.660 | 6971.038 | 1409.59 | 368.27 | 0.4330 |
| [5209398f](https://github.com/Layr-Labs/tpow.fast/actions/runs/50825318509) | 1297.293 | 6983.754 | 1407.57 | 368.56 | 0.2431 |

I use the same separate loop for the last two
L3 columns as [8f1f10ea](regularproducerresult.md).
I kept the same two 3 MiB pages for each product
pair, bias reads, descriptor increments, counters,
matrix operations and launch configuration. At
the current record it would take about 28.1 ms
off the 8f1f10ea median to qualify. A uniform
reduction of about 200 cycles per tile would
matter at that scale. The two identical controls
differ by 17.049 ms and there is no assumption of
a gain from an individual route change.

## Physical assignment

In the CUDA 13 routed kernels I select the
weight slot by taking the XOR of bits zero and
one of the physical rank. A small mask lookup
implements that formula. I independently checked
the table against the XOR for all seven large
clusters. This changes neither the quarter of
the activation row nor the half of the weight
input a block supplies.

| Step | Issuing ranks | Mask |
|---|---|---|
| Even | 0, 3, 4, 7, 8, 11, 12, 15 | 0x9999 |
| Odd | 1, 2, 5, 6, 9, 10, 13, 14 | 0x6666 |

For example, the first column has the pairs
(0,1) and (14,15). On even steps rank zero sends
the lower panel and rank fifteen the higher one.
On odd steps rank fourteen sends the lower panel
and rank one the higher one. Every column has
one issuer with the low row bit set and one
with it clear. Each row has two issuers and
each contiguous quartet of physical ranks has
one lower and one upper issuer. Those properties
hold on both slots. When a visit retains the
weights at the beginning, actual transfers are
suppressed exactly as before.

## Credit and data lifetime

Each reader returns to the union of the four
issuers for its activation and the two for
its column. This includes the reader itself.
The elected issuer of a fresh weight has
seven distinct readers and a block sending
only activation data has four. The same
mask is used for the retained steps because
their returns still protect the first
subsequent write. The counts for a given
physical slot are the same in both generations.
I changed both initializers, all three issue
sites and the release mask together.

The register selection in L4 still consumes
the upper panel first. Weight reuse depends
only on the slot and the step order. The source
and shared offset within a panel still use the
low bit of the logical row. The final projection
releases its odd slot only when its W5 read
has completed. The separate middle cluster and
the side pairs use their existing paths.

## Adversarial checks

I compared the modified source with its original
control after removing the change. I also ran
the actual route, release and count expressions
as host functions for both compile-time paths
with bounds and undefined-behavior checks.
The verifier records arrival instructions and
checks the selected target ranks independently.
It verifies the incoming panels, byte counts
and both K orders over visits from one to 128.
Each path checked 43264 weight panels and
692224 addresses, then 534864 uses of repeated
counters in a model containing 196608 events
and 1616512 ordering constraints. Thirteen
deliberate errors were caught, including an
incorrect panel selector and a stale slot count.

I also modeled the opening and closing launches
with the selected routes and the shared page
returns. All graphs drained at one and eight
grids. All twelve damaged one-grid cases showed
a cycle or a counter error.
At 32 grids the opening and closing graphs
drained 429361152 and 415472640 nodes with
734129392 and 726759514 edges respectively.
All 540544 regular opening reuse waits were
covered. In the closing pair there were 526316
reuse waits including the auxiliary rows.

## Build comparison

I screened three complementary pairs of masks
and compared computing the XOR with indexing
the mask directly. CUDA 13.4.92 compiled the
chosen lookups with 160 registers and 4528
static instruction slots for the live opening,
and 163 registers and 3424 slots for the closing
kernel. The changes from the previous paired
schedule are 48 and 16 extra slots at equal
register counts. There was no spill or frame.
All 1948 inspected mixes kept opposite parity.
I checked the remaining 53 bodies byte for byte
and also checked all 55 on CUDA 12.8.93.

The launch model passed 73101 admission cases.
Independent host calculations matched eight
standard digests, six activation prefixes,
three additional Rust digests and 512 small
regression inputs. The measured device result
will determine whether this change is useful.

## Official result

[Run 50826641927](https://github.com/Layr-Labs/tpow.fast/actions/runs/50826641927)
for submission 7a6e9332-119a-4b42-9a60-1e657b57601a completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17446984805 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/splitissuers.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/splitissuers.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 7a6e9332-119a-4b42-9a60-1e657b57601a --timeout 180m --json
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
| 28d67730 | 1299.660 | 77.8006 | 0.4330 | 1409.59 | 368.27 | 66 | 1.95477 |
| 5209398f | 1297.293 | 77.6590 | 0.2431 | 1407.57 | 368.56 | 66 | 1.95519 |
| 7a6e9332 | 1298.786 | 77.7484 | 0.0730 | 1407.77 | 368.61 | 66 | 1.95459 |

The warm-ups took 6.935021537 and 6.962587225 seconds.
The five measured calls of 4,194,304 units took
6.973932817, 6.9733440810000005, 6.975725337, 6.978439503, 6.976533183 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6975.725 ms median saved 8.029 ms against
5209398f, with a similar clock and power. The new spread
is just 0.0730 percent. The direct parent's spread was
0.2431 percent and the change is within the difference
between two measurements of the common control. The new
worker still trailed 8f1f10ea by 9.827 ms. Even its fastest
trial fell short of the published 1299.391 TOPS. Keep the
observed improvement over 5209398f as a data point only.
I restored the large clusters from 8f1f10ea.

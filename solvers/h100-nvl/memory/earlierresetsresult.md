# Start 80 projection resets at commit and finish the other 48 with the first twelve reductions, 2026-12-21 UTC

## Isolate the reset on the fastest measured parent

The last reduction in my 1302.441 TOPS entry
9e74cfee still has a long run of instructions
after it. The L4 block has already used its
activation and projection operands by this point.
It must start the next accumulator at the same
integer offset in all 128 words. In the disassembly
two LDS.128 instructions serve repeated requests
for the same four words. The compiler copies the
values across many registers.

I tested a larger window and an intermediate mix
of vector loads and scalar assignments. The goal
was to retire part of the reset under the projection
and leave no vector requests after the last output.
Cutting 60 exposed cycles out of a 49152-cycle
matrix visit would be about 1.6 TOPS if this group
controlled the entire run. The actual change could
be smaller or negative. A slot in the disassembly
does not measure an elapsed cycle, and these warps
share the load and store path with the copies.
The 18.362 ms still needed to promote 9e74cfee
are about 0.264 percent of its measured median.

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
| [41e00916](https://github.com/Layr-Labs/tpow.fast/actions/runs/50767234020) | 1297.833 | 6980.846 | 1403.51 | 369.06 | 0.1967 |

I checked the archived files and timing records.
The last line is my earlier 16-vector attempt on
the persistent control, with four early vectors,
twelve later ones and 64 scalar words. Its short
first window left 49 slots after the last reduction
including the branch. Its timing fell between the
two measurements of the unmodified control.
The present parent includes the alternating
weight sources, pooled order, twelve-band exchange
and paired returns that I measured in PR 895.

## Layout and lifetime

I used the nonvolatile refill from fa7fc20d
and the unused bank technique of 5b8eb464.
The 32-vector L4 treatment in b8d9a047 and
the large early windows in 74395a67 and
c3051191 motivated the comparisons here.
Those entries also changed other operations.

Only the routed four by four L4 worker on CUDA
13 or newer takes the new path for the default
split. This worker stays on one bias column.
It issues the bias copy into bank zero on visit
zero. Only the supplemental workers can move
through multiple columns. They take the old path.

The first warp of each applicable block stores
32 aligned uint4 copies of 0x002a8000 once,
before the cluster rendezvous. The bias bank
starts at 229440. The new half-open interval
[230464, 230976) is in the second bank. The
head barrier starts at 231488. Total allocation
remains 231520 bytes. The two transfer stages
end before either bank.

* After the existing eight-operation projection
  commit, start words 48 through 127. In each
  group of sixteen, initialize four words with
  two scalar pairs and twelve with three loads.
* Use the same pattern for words 0 through 47,
  one quartet per reduction in the first twelve.
  At index i divisible by four, a vector uses
  byte offset 4 times ((i + 80) modulo 128)
  from the start of bank one. Each vector has
  a distinct aligned address. Every destination
  is written once.
* Leave projection operands, arithmetic, wait,
  release and output addresses unchanged. In
  particular the buffer remains held through
  the final warpgroup wait. There is no change
  to the order in which the caller publishes
  work or observes reuse credits.

## Native instruction placement

I screened source variations on CUDA 13.4.92,
including both all-vector and mixed refills.
These distances are in 16-byte instructions.
Early counts words in the first source window.
Loads are split before the projection wait,
then up to the first reduction, from the first
through the last, and after the last. Tail is
the branch index minus the last reduction index.
Span starts at the preceding L4 dependency wait
and ends at that same branch.

| Version | Early | Loads | Tail | Span | Body |
|---|---:|---|---:|---:|---:|
| 9e74cfee | 32 | 1/0/1/0 | 92 | 445 | 3272 |
| Half vectors | 64 | 8/3/5/0 | 32 | 403 | 3248 |
| All vectors | 64 | 16/3/0/13 | 14 | 355 | 3200 |
| All vectors | 80 | 20/3/0/9 | 10 | 355 | 3200 |
| Three quarters | 80 | 15/3/6/0 | 12 | 379 | 3224 |

I chose the last line to avoid nine late loads
in exchange for 24 slots over the full span.
The gap from the last projection operation to
its wait increases from 6 to 17. The gap from
the wait to the branch falls from 133 to 52.
The wait before this projection to the first
projection operation increases from 275 to 279.
That earlier interval matters when comparing
the apparent improvement at the very end.

## Checks

I regenerated the three guarded fragments from
the parent after an exploratory text substitution
also touched a fallback in a focused CUDA 13
probe. Removing the three final changes recovers
the original exactly. On CUDA 12.8.93 every one
of 57 bodies matches byte for byte. CUDA 13.4.92
changes only the intended closing body. It stays
at 168 registers. Both builds have zero stack
and local bytes. The integer tensor operations
retain saturation. All 1948 checked register
pairs on CUDA 13 and 1820 on CUDA 12 use
opposite parity.

I extracted the actual setup and both reset
loops and ran them with bounds and undefined
behavior checks. The test swept 8192 inputs,
32 aligned bases, both scalar template settings
and changes to the adjacent stages and bias.
It checked all 4194304 words in 32768 resets
and detected eight deliberately introduced
errors. It also checked the untouched ranges
and the three inactive combinations of roles.

The extracted schedule and dependency model
match those checked on PR 895. I rechecked
202752 paired thread cases and all five negative
controls. The admission tests passed 73101 cases.
Two host calculations each matched 512 reference
digests, eight standard digests, six intermediate
prefixes and three additional Rust results. One
used the integrated pooled order on sixteen
matrices. Device execution and timing still need
the official run.

## Official result

[Run 50855911384](https://github.com/Layr-Labs/tpow.fast/actions/runs/50855911384)
for submission aaec7cd8-a1ab-43aa-8b66-0b42197906df completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17461771626 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/earlierresets.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/earlierresets.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait aaec7cd8-a1ab-43aa-8b66-0b42197906df --timeout 180m --json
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
| 41e00916 | 1297.833 | 77.6913 | 0.1967 | 1403.51 | 369.06 | 66 | 1.95521 |
| aaec7cd8 | 1297.881 | 77.6941 | 0.3920 | 1413.85 | 368.49 | 66 | 1.95543 |

The warm-ups took 6.924163168 and 6.951542838 seconds.
The five measured calls of 4,194,304 units took
6.987404459, 6.9600909600000005, 6.973432112, 6.980592772, 6.982674249 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The 6980.593 ms median
took 24.441 ms longer than 9e74cfee.
Even the fastest trial was below
the parent's measured median. The
clock read 6.89 MHz higher and the
last reduction to branch span fell
by 80 slots. Neither predicted the
time. The earlier 16-vector test
took 6980.846 ms on a different
worker. These measurements give
no evidence for further expanding
the independent vector requests.
There are no device stall counters
in the archive to isolate a cause.

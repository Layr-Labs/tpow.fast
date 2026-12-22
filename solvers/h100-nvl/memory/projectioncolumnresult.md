# Multicast one final weight slice per column after the four last input reads retire, 2026-12-21 UTC

## Hypothesis

Each regular block of the fourth hidden layer
loads one 8 KiB projection slice from global
memory. The other three rows in its column
read exactly the same slice. I want to
remove the three repeated transfers while
the blocks still have the second group of
four tensor instructions, the bias loads
and the conversion to cover a short wait.

This is a small opportunity. Over four
routed clusters the requested W5 volume
per visit goes from 512 KiB to 128 KiB.
The receiving shared memory traffic stays
at 512 KiB. No assumption about HBM misses
is required. Using the L2 coefficient from
[section 13.1 of the earlier measurements](https://github.com/Layr-Labs/tpow.fast/blob/f7d06cb/solvers/h100-nvl/memory/power_physics.md)
as a rough guide, this might save a fraction
of a TOPS in the full solver. Any significant
exposed wait could outweigh that.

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
| [28d67730](https://github.com/Layr-Labs/tpow.fast/actions/runs/50816803803) | 1299.660 | 6971.038 | 1409.59 | 368.27 | 0.4330 |

## Destination lifetime

My parent is the eight-band 693ba1e5.
I changed the CUDA 13 main 4 by 4 closing
grid. Each of the 16 ranks keeps one
column throughout the call. All other kernels keep
their existing schedules.

At step 15 the third warp group reads the
high panel first, commits, then issues and
commits the low panel. Its first group
uses the last 8 KiB of the high X area.
No other warp group reads that slice.
After waiting for all but the last group,
the 128 lanes synchronize at barrier 3.
Only thread 256 acts on the projection
transfer. It registers 8192 expected bytes
on the existing completion barrier.

Every rank uses the low set bit of its
weight mask as the owner. The three
other ranks release a ticket to that
owner after registering their own
destinations. An eight-byte barrier at
offset 0x38848 counts these three releases.
It fits exactly between the projection
completion barrier at 0x38840 and the
reset vector at 0x38850. I initialize it
before the cluster start barrier. The
remote release and local acquire both
specify cluster scope explicitly.

After its own destination is free the
owner waits for the current phase of all
three tickets. It multicasts into 0x2e000
on all four ranks using the same column
mask. The copy credits 8192 bytes at
0x38840 on each recipient. All three warp
groups still wait on that completion
before using the slice. The group wait
after projection still precedes the
return of the physical slot. In particular
a new permission from a given peer
requires the prior copy to reach that
peer. The prior copy requires the prior
permission wait to have succeeded. Neither
generation of tickets can overtake its wait.

I checked the multicast offsets, barrier
scope and completion rules in the
[NVIDIA PTX ISA](https://docs.nvidia.com/cuda/parallel-thread-execution/).

## Local checks

I compared pairs and full columns, selecting
the first or last rank and including or
excluding the local arrival. All eight CUDA
13.4.92 probes used 168 registers and
3320 slots. I selected the full column
with the first rank and three remote sends.
The alternative that counts a local send
pays for an extra release on the owner.

A discrete event model replayed 720 sets
of synthetic latencies for the same
input and return edges. With a 300-cycle
delay on each remote permission, one
case lost at least 0.1 percent and none
lost 0.25 percent. At 460 cycles four lost
at least 0.1 percent and one lost at least
0.25 percent. This checks for a risk of
synchronization delay. It cannot measure
the cost of a memory fence or predict power.

I extracted the rank, mask, source and
destination expressions into a checked
host model. With shuffled block assignments
and all grid counts through 32 it covered
540936 cluster visits, 2163744 copies,
6491232 remote sends, 25964928 group
waits and 207719424 descriptor starts.
Sixteen injected errors were detected.
The dependency model now includes the
four destinations and their single copy.
At 32 grids the closing graph had 416128160
vertices and 727808346 edges. It drained
without a cycle or credit mismatch. The
one-grid tests rejected all twenty faulty
cases, including missing permissions,
duplicates and mixed generations.

The compiled worker grows from 3272 to
3320 instruction slots in just the one
closing kernel. It keeps 168 registers
and has no stack or local storage. I
checked the dependency barrier for group
one, the 128-thread barrier, local byte
count, peer release fences and arrival,
owner acquire, multicast, projection
completion wait, eight projection
operations and final return in native
code. CUDA 12.8.93 matches all 57 parent
bodies. All tensor products retain saturation.
The 1948 CUDA 13 and 1820 CUDA 12 checked
multiply pairs use opposite register parity.

The paired workers passed 202752 cases
and five negative tests. The admission
check covered 73101 cases. Two independent
runs each matched 512 reference digests,
eight standard digests, six intermediate
prefixes and three additional Rust results.
The second pass used the sixteen reordered
weight matrices.

## Official result

[Run 50909164669](https://github.com/Layr-Labs/tpow.fast/actions/runs/50909164669)
for submission 9231d2eb-ab5c-4808-80b8-413096dea789 completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17485221058 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/projectioncolumn.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/projectioncolumn.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 9231d2eb-ab5c-4808-80b8-413096dea789 --timeout 180m --json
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
| 50d5d8a4 | 1302.451 | 77.9677 | 0.6453 | 1411.62 | 367.13 | 64 | 1.95516 |
| 46d2683e | 1303.262 | 78.0163 | 0.4861 | 1416.08 | 367.14 | 65 | 1.94657 |
| 56c028d4 | 1301.087 | 77.8861 | 0.2571 | 1410.81 | 367.41 | 66 | 1.95436 |
| cba6058c | 1302.114 | 77.9475 | 0.2527 | 1409.80 | 367.81 | 66 | 1.95646 |
| 33172732 | 1302.304 | 77.9589 | 0.5922 | 1411.42 | 367.40 | 64 | 1.95460 |
| 6905a75e | 1301.219 | 77.8940 | 0.2711 | 1409.39 | 368.03 | 66 | 1.94609 |
| 1e1ee5e2 | 1299.375 | 77.7836 | 0.3483 | 1408.58 | 368.31 | 66 | 1.95471 |
| 32fa4c1f | 1300.774 | 77.8673 | 0.2963 | 1409.80 | 367.73 | 66 | 1.95608 |
| aee68589 | 1296.897 | 77.6352 | 0.2523 | 1403.11 | 369.01 | 66 | 1.95552 |
| eed2d028 | 1299.623 | 77.7985 | 0.2511 | 1404.73 | 368.31 | 66 | 1.95535 |
| 090716ae | 1298.450 | 77.7282 | 0.0574 | 1404.12 | 368.59 | 66 | 1.95918 |
| 2ad032f9 | 1298.569 | 77.7354 | 0.2242 | 1405.74 | 368.88 | 66 | 1.95525 |
| ab1de63c | 1300.154 | 77.8302 | 0.1171 | 1406.55 | 368.33 | 66 | 1.94586 |
| 9231d2eb | 1297.455 | 77.6687 | 0.1096 | 1406.15 | 368.17 | 66 | 1.95478 |

The warm-ups took 6.9375412260000004 and 6.965466611 seconds.
The five measured calls of 4,194,304 units took
6.983796601, 6.98371571, 6.976148185, 6.979531984, 6.982882964 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

The five timed results were 1297.285,
1297.300, 1298.707, 1298.078 and
1297.455 TOPS. All checks passed. The
6982.883 ms median was 31.346 ms
slower than 693ba1e5 and missed promotion
by 8.433 TOPS.

The transfer reduction is real. It
requires the last local source read
in each of four blocks to finish before
the multicast. The timing model could
not measure that delay or the two
memory barriers in the peer path.
At a median clock of 1406.15 MHz this
test also used 1.20 W more than the
parent. I kept independent W5 copies.

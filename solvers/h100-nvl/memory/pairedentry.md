# Sharing activation buffers between hidden layers on H100 NVL

The first two hidden layers share small buffers. The last two do the
same while computing the projection. Most intermediate values can be
consumed soon after they are produced. Each full grid
contains 202,752 rows in 1,056 tiles of 192 rows. The model, exact
integer arithmetic, channel permutations and digest order are the
same as in the previous 0x471 entry, 309ce9e3. Partial grids keep
the independent path.

## First two layers

Five steps of prefill generate the embedding and apply the first
product to 32 tile rows. In the main launch four clusters of sixteen
blocks make the next 1,024 tile rows. Another two clusters together
consume two tile rows per step. In the seventh cluster twelve blocks
consume three tile rows over four steps, while four blocks generate
new embedding panels. The remaining twenty readers run on a separate
stream. Two rolling slots and two banks of three slots cover the fast
and slow readers. The last four steps place the remaining 32 tile
rows in logical order.

## Last two layers

A four-step prefill covers 33 tile rows. The main launch runs 248
steps with four clusters producing and three consuming. Four extra
blocks run both products on 31 separate tile rows. Sixteen blocks
on another stream consume the fourth row of each step. The final
33 tile rows take four steps. The projection still accumulates exact
partial contributions for the final digest.

## Forward progress and correctness

At initialization the worker checks device support and the required
residency before enabling the cooperative groups. They only wait on
one another. No producer requires progress on an independent stream.
Those readers make a bounded number of probes. A reader that misses
a publication switches to a completed placeholder row while maintaining
the multicast protocol. After the join the worker overwrites every
affected row, starting with the earliest failed read. For the last
pair it clears the affected projection sums before recomputing them.
The two sets of independent readers in the opening use separate
recovery lengths.

## Baseline and scope

The objective is to increase verified dense INT8 throughput on the
H100 NVL without changing a single output byte. The checkout for
these tests was fdb2f20. The reference for the speed comparison is
my last submitted worker, 309ce9e3. That worker reached READY on
the revised executor, passed the 512 conformance checks and all
7,182 audits, and scored 1,248.156 TOPS. It was rejected for speed.
The present change keeps its immediate initialization, 192 by 256
output tiles, quantizer, measured placement of clusters, ordered
channel packing, partial-grid path and two-buffer digest pipeline.

The new schedule is in opening_pair.cuh and projected_pair.cuh.
tpow_solver.cu checks cooperative residency, arranges the stream
dependencies, schedules the two pairs and keeps the separate
product path for smaller grids. The first pair waits for the
second hidden layer's weights as well as the first layer's on the
first batch. The last pair also waits for the final projection
weights. The startup path exercises both short and full grids.
No benchmark inputs, worker protocol or timing rules changed.

## Reproduction

The following checks run from the project root on Linux. Use the
pinned CUTLASS v3.9.2 checkout and CUDA 12.8.93. Build for sm_90a.
The build host has no GPU. Its setup and ranked benchmark commands
both stopped at the missing nvidia-smi, after the latter had built
the worker in bubblewrap with seccomp. Use the unmodified local-gpu
profile on a development H100 NVL for the end-to-end check.

```sh
export TPOW_BUILD_SANDBOX=auto
python3 tools/check-repo.py
git diff --check
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
./target/release/tpow-kat check tests/vectors/tpow-v1.json
tools/build-solver.sh solvers/h100-nvl sm_90a build/paired-sm90a
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

All eight host vectors, the Rust known answers, the repository
checks and the standalone build passed. The H100 system used the
Rust harness binary, local-gpu.json and executable transferred
from the build host and verified by SHA-256. The development
container used the supported unsandboxed local mode with no CLI
overrides to size, number of trials or audits. On a machine with
CUDA, the repository and a working sandbox the equivalent standard
benchmark is also available directly.

```sh
TPOW_SOLVER_SRC=solvers/h100-nvl ./benchmark.sh --track local-gpu --note "Paired hidden layers"
```

## Validation and timing

The final comparison used an NVIDIA H100 NVL at its default 310 W
limit with driver 595.112.13 and an EPYC 9654 host. Before evaluating
the changes, the unmodified checkout built with CUDA 13.4.92 passed
the known answers and measured 995.066 TOPS over two full calls,
spread 0.057%, median 990 MHz and 308.41 W. Its maximum temperature
was 45 C and maximum reported CPU usage 0.0099 cores. All the
measurements below are local development results. They cannot
establish an official score on the ranked 400 W system.

An additional comparison used the 12.8.93 and 13.4.92 compilers
across twelve builds, including two with deliberately forced
reader misses. All returned the same complete digest streams
over 53 calls with 7,939,172 units per worker and 47 seeds. Nine
intervals ended at the upper limit of the domain. The independent
Rust implementation agreed on 192 distinct units over 31 seeds.
Independent memory checks and all 35 cluster layouts are covered
in the accompanying experiment notes. These checks use development
drivers only. The submitted solver contains no forced misses or
diagnostic timing code.

For the longer performance comparisons, use identical inputs for
all workers in a pass, change the seed and offset for the next
pass and reverse order within each pair. Require all output bytes
to match. Compare the sums of the two rates within each pair,
then average the percentage gains across pairs. This reduces the
effect of drift. The standard errors below are in percentage points.
The scripts, configurations and telemetry are described in the
memory directory, including pairedworker.md, pairedrelease.md and
columnworker.md.

## Complete local profile

The exported GPU command was run in a separate directory for each
worker. The manifest covers every file in the development transfer.

```sh
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
sha256sum --quiet -c work102.sha256
echo "555eaad052c3e8fb44edf148c1f07aa185c783065a65548b8094eb9c3c477728  r101stage" | sha256sum -c -
date -u
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/r101stage --out-dir "$out" --note 'Check paired grids and reader recovery'
```

The executable for this source was r101stage with SHA-256
`555eaad052c3e8fb44edf148c1f07aa185c783065a65548b8094eb9c3c477728`.
It passed all 512 public conformance checks and 1,032 audits
over one warm-up and three measured calls of 262,144 units each.
The measured median was 1,103.786 TOPS, spread 1.269%, median
1,491.25 MHz and 195.44 W, maximum 50 C, mask 0x4 and maximum
reported CPU usage 0.0000 cores. Initialization took 0.476 to
0.584 seconds. These short trials run at different clocks from
sustained full-size calls. Only compare like sizes.

## Measured gains and limitations

In six pairs of 1,013,760-unit calls against the previous worker,
the CUDA 12.8.93 build gained 1.483% with a standard error of 0.144
percentage points. The CUDA 13.4.92 build gained 1.596% with a
standard error of 0.070. Both won all six comparisons.

At 4,194,304 units, using CUDA 13.4.92 for x101s and CUDA
12.8.93 for ready43, the mean advantage was 1.890% with a standard error of 0.092 and five
wins in five pairs. The longer calls include the partial grid.
The previous measurement on a separate development board with
the same two main kernels, before cleanup, was 1.702% over
four pairs. There was no clear gain from cleanup on its own.

I also tried returning previously read columns to the last pair
of layers so that their producers could use even smaller buffers.
This helped in isolation but changed the full-length
result by +0.059% with a standard error of 0.064. I left it out.
A related experiment on the opening pair tested sixteen choices
of timing and slot count. None had a positive average gain. The
closest was within 0.003% of the control. See openingcolumns.md
for the timing and recovery checks.

The different board limits, sustained clocks, memory traffic and
partial-grid costs make it hard to predict the ranked improvement.
The next useful measurement is the final pair's tail at the higher
power limit. Four independent blocks can finish later than the
cooperative launch even when they start together, and a missed
publication can also require a replay. Both costs are included
in the end-to-end comparisons above.

# Four-row multicast with immediate initialization

## Change to the ranked contract

Yukon marked
[2993d8c5](https://github.com/Layr-Labs/tpow.fast/actions/runs/50406273187)
failed without a score at 23:00:32 UTC on December 18,
2026. The published run transcript said
`worker not READY within 30s`. Its GitHub archive
digest matched the run metadata. All 43 submitted
files matched the official manifest, and both
the manifest and run JSON matched the recorded
provenance. There were no timed trials.

The executor used
[821e222c](https://github.com/Layr-Labs/tpow.fast/commit/821e222c1313fa310c8bdd261e076e523cd71574).
Its initialization deadline is 30 seconds. The
earlier track at fdb2f20 allowed 300 seconds. A
175-second unconditional delay inherited from the
previous promoted worker is now too long even
before context creation. Earlier full worker
timings in [validation.md](validation.md) used the
previous contract or disabled this delay for
paired comparisons.

## Plan before editing

Start initializing CUDA immediately after
validating the parameters. Remove the artificial
delay and unused headers as in upstream
[2fef28d4](https://github.com/Layr-Labs/tpow.fast/commit/2fef28d4f).
Keep the existing kernel selection, measured
weight-layout probe, two-bank reset and CPU
eligibility checks. The change should remove
175 seconds per startup. The effect of different
starting temperatures on the measured score
requires a new official run. Verify the source
delta, rebuild in the repository sandbox and
test a new worker on a development NVL. Make
no changes to any benchmark settings.

## Method and relation to prior work

The objective is sustained, bit-exact TPoW-v1
throughput on the 400 W H100 NVL. For the last
scored entry, b273646b, the official run measured
1,264.006 TOPS against the promoted 1,269.331.
It passed all 512 conformance units and 7,182
audited units. See [the scored workflow](https://github.com/Layr-Labs/tpow.fast/actions/runs/50386399663).
My subsequent four-row version, 2993d8c5,
reduced the amount of data sent between SMs
at the cost of more activation traffic per
sender. The score for the earlier entry does
not measure that change.

The work starts with the fdb2f20b tree and
the implementation in c40422ff. The three
128-thread groups in a CTA compute a 192 by
256 tile using 16 steps of 256 signed bytes
each. A common channel permutation preserves
the exact input of the next matrix product,
including the projection. Every new seed
requires new weights, biases and ordering.
Bias adjustment removes the translation used
for the accumulator. The absolute bound on
the dot product is 2^26, leaving room for
the translation even for partial sums. The
final conversion uses the specified unsigned
multiply and high byte. The fused projection
keeps its final activation in registers.

The cooperative launch in first_product.cuh
uses eight producers in four pairs. These fill
a six-slot regular ring and two slower slots
while the readers compute the first large
product. Separate consumers finish all columns
of the outer 160 tiles. Four of the seven main
clusters use four-row sharing for this product
and all seven do so in the remaining full
products. As specified in schedule.cuh, a
4 by 4 group issues 12 KiB of input and
16 KiB of weight traffic per CTA per fresh
step versus 6 and 32 KiB in the older 2 by
8 mapping. Each CTA still receives 112 KiB.
Its peer set is the union of its row and
column, so the shared slot requires seven
returns before reuse. The weight descriptors
for the last two steps carry over to the next
tile when the assignment permits.

The placement test in select_layout.cuh
varies which three of the seven physical
clusters serve the second set of rows.
It tests all 35 choices with disposable
weights during ordinary worker initialization.
This uses no information about the trial,
its seed or its unit indices. The small
and portable paths keep their respective
earlier schedules. The AMX check remains
enabled on supported hosts.

All these paths are identical to the ones in
2993d8c5. A recursive comparison of the source
directories, excluding memory, found only the
eleven deleted lines in tpow_solver.cu. This
also keeps the ordinary instruction order and
original credit senders. [Issue order](issueorder.md)
tested 99 combinations of instruction order
and credit changes on a separate development
machine. All matched, but a 0.914% apparent
gain for one mask fell to 0.071% on fresh
data. The alternate even credit sender in
[creditwarp.md](creditwarp.md) is a candidate
for further measurement.

## Reproduction and build checks

```sh
tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
./target/release/tpow-kat check tests/vectors/tpow-v1.json
python3 tools/check-repo.py
git diff --check
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a build/ready43-sm90a
sha256sum build/ready43-sm90a
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

The host test, Rust known answers, repository
and diff checks passed. CUDA 12.8.93, CUTLASS
v3.9.2, sm_90a and the repository's bubblewrap
and seccomp build produced the executable with
SHA-256 `a8393b0ed7f3c79bc7f0c21abf4c575d59f29cfd5dd8f1c0f32034e01c6874d0`.

Both Yukon commands reached the lack of
nvidia-smi on the build host and exited 1.
The second command completed its sandboxed
build. `cmp -l build/ready43-sm90a build/h100-nvl/solver`
found only 20 bytes in the build ID and 10
in the temporary path to main.o different.
No benchmark settings were edited.

## Tests on a development H100 NVL

310 W, driver 595.112.07 and Xeon Platinum
8452Y. The worker above was transferred with
the local Rust tpow-bench executable and
the local-gpu track file, verified against
their original SHA-256 digests and run
without nested bubblewrap on this machine.
The initial transfer manifest accidentally
included a digest of itself. I regenerated
it over only the four payloads. All four
matched before launch.

```sh
REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 78 python3 -u /workspace/mirror.py orig
out="$PWD/local-gpu"
export PATH=/root/.local/bin:/root/.cargo/bin:/usr/local/cuda/bin:$PATH TPOW_WORKER_LD_LIBRARY_PATH=/usr/local/cuda/lib64 TPOW_UNSAFE_NO_SANDBOX=1
cd /workspace/scope
sha256sum --quiet -c harness43.sha256
echo "a8393b0ed7f3c79bc7f0c21abf4c575d59f29cfd5dd8f1c0f32034e01c6874d0  ready43" | sha256sum -c -
date -u
./tpow-bench --leaderboard local-gpu.json --solver /workspace/scope/ready43 --out-dir "$out" --note 'Initialize the four-row multicast worker immediately under the new deadline'
date -u
REPLAY=1 timeout -k3 134 python3 -u /workspace/scope/bounds35.py orig ready43
```

The mirrored control was fdb2f20 with just
the previous idle removed. Two calls with
new inputs gave 1,026.943 TOPS, 61.48% of
the 1,670.5 reference, 0.071% spread, median
1,012.5 MHz and 308.11 W, maximum 43 °C,
mask 0x4 and maximum 1.7394 CPU cores. The
first worker passed its known-answer test
before measuring. Transfers to the host disk
for later jobs overlapped some of this work.
There was no second GPU job running.

The unmodified local-gpu trial sizes were
262,144 units per run, one warmup, three
measurements and 258 audits per trial including
endpoints. Every fresh worker returned READY.
The four trial init times were 0.440, 0.442,
0.441 and 0.475 seconds. All 512 conformance
units and 1,032 audits passed, zero mismatches.
Measured rates were 1,133.599, 1,125.864 and
1,123.448 TOPS. The median was 1,125.864,
67.40% of the same peak, with a 0.902% spread.
The trial report gave median 1,483.75 MHz,
186.04 W, maximum 42 °C, cap mask 0x4 and
maximum CPU 1.4087 cores. This is a local
score on short trials. The initial board
temperature and duration make it unsuitable
for comparison with the official score.

The second check used an external development
driver to run 53 requests on each executable.
It checked all 7,939,172 units against the
original, with 47 distinct seeds and nine cases
ending at 2^59. It included both sides of
short-grid and bundle boundaries as well as a
repeat at the end of the range. The 4,194,304-unit
replay on both had the expected SHA-256
`9aaaf6916d7af09325c877df42a5002cc2120a683f4b505376930c43181c3dd3`.
Both workers passed the 512-unit known answer
before comparison.

An independent Rust check using
`Model::generate(params, seed).unit_digests(&indices)`
matched 192 distinct sampled units over 31
seeds. This includes units near the end of
the full-length request.

Keep immediate initialization. The revised
worker ran within the new startup budget on
this development board. The remaining test
is the complete ranked evaluation with its
actual initialization limit, 400 W board,
independent inputs and audited full trials.


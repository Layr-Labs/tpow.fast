# Join the CPU suffix at the L12 event and overlap setup on three streams

## Evidence

My control is PR 1473 at 1311.584 TOPS.
It needs about another 6.925 ms off the
median under the present promotion rule.
The GPU instructions and communication
are already very close to the throughput
limit at the observed sustained frequency.

0xChqrles PR 1483 used the same device
code with a different host schedule. The
five official rates gave 1308.481 TOPS.
Its accompanying measurements on other
hardware suggest small savings from a
later CPU launch, overlap in preparing
the weights and better timing of the CPU
join. The reported difference for the first
two changes is of order two milliseconds.
That is too small to resolve confidently in
one official run. It is also less than the
current gap. A robust handoff is useful if
we can carry it to a faster device schedule.

I read both schedules, checked the memory
ownership and tested a third choice. The
existing CUDA graph boundary between L12
and L34 gives the host a completion signal.
It leaves the whole L34 pass to cover the
final CPU work and possible scheduling
delays. The cost is a shorter CPU window
and thus potentially more units for the GPU.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [b3054aa3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51274107465) | 1310.109 | 1414.11 | 366.21 | 0.6338 |
| [9a9fb54f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51306365202) | 1309.406 | 1412.03 | 366.34 | 0.4378 |
| [a05ced20](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310029942) | 1308.009 | 1404.93 | 366.35 | 0.9619 |
| [f165c736](https://github.com/Layr-Labs/tpow.fast/actions/runs/51310693608) | 1308.485 | 1414.05 | 366.34 | 0.3664 |
| [679f2ec3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51311322784) | 1308.047 | 1409.19 | 367.03 | 0.1771 |
| [9c72a086](https://github.com/Layr-Labs/tpow.fast/actions/runs/51312553822) | 1309.797 | 1413.24 | 366.70 | 0.5798 |
| [022a713e](https://github.com/Layr-Labs/tpow.fast/actions/runs/51314788654) | 1309.151 | 1413.65 | 366.21 | 0.4549 |
| [8da01c85](https://github.com/Layr-Labs/tpow.fast/actions/runs/51318173427) | 1305.577 | 1407.36 | 366.83 | 0.8199 |
| [8fb7b4d1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51319347134) | 1310.756 | 1415.47 | 365.48 | 0.3677 |
| [b2db84ad](https://github.com/Layr-Labs/tpow.fast/actions/runs/51322038969) | 1308.701 | 1407.77 | 366.80 | 0.4065 |
| [f5631050](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323210321) | 1308.466 | 1412.84 | 366.54 | 0.5342 |
| [902cea4f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51323788784) | 1308.145 | 1412.43 | 366.22 | 0.3611 |
| [e4b5f3b4](https://github.com/Layr-Labs/tpow.fast/actions/runs/51326442620) | 1310.423 | 1416.69 | 365.79 | 0.4249 |
| [e007400f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51327883261) | 1307.720 | 1412.43 | 366.60 | 0.3766 |
| [1bcb48b8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51334444879) | 1306.479 | 1412.64 | 367.05 | 0.1559 |
| [124e5c51](https://github.com/Layr-Labs/tpow.fast/actions/runs/51335646860) | 1303.692 | 1406.15 | 367.04 | 1.0133 |
| [919046ca](https://github.com/Layr-Labs/tpow.fast/actions/runs/51336739100) | 1309.907 | 1416.49 | 365.91 | 0.4146 |
| [0a52f0c1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341323392) | 1311.584 | 1411.64 | 365.49 | 0.4701 |
| [105f74be](https://github.com/Layr-Labs/tpow.fast/actions/runs/51341963447) | 1308.031 | 1410.41 | 366.04 | 0.3240 |
| [d30a8e09](https://github.com/Layr-Labs/tpow.fast/actions/runs/51342841207) | 1299.842 | 1409.80 | 368.70 | 0.4893 |
| [9a7788b5](https://github.com/Layr-Labs/tpow.fast/actions/runs/51343530360) | 1306.124 | 1417.30 | 366.37 | 0.2754 |
| [dec31781](https://github.com/Layr-Labs/tpow.fast/actions/runs/51344424520) | 1309.686 | 1415.88 | 365.81 | 0.2375 |
| [6fe4f44a](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345154919) | 1302.432 | 1402.09 | 368.09 | 0.5542 |
| [8e70ed3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51345846122) | 1307.901 | 1410.00 | 366.72 | 0.1970 |
| [25d44bf1](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348194872) | 1308.828 | 1408.58 | 366.84 | 0.3062 |
| [6ea03289](https://github.com/Layr-Labs/tpow.fast/actions/runs/51348900562) | 1308.481 | 1410.00 | 366.69 | 0.3220 |
| [20209763](https://github.com/Layr-Labs/tpow.fast/actions/runs/51350245937) | 1308.823 | 1410.00 | 366.85 | 0.2676 |
| [ae6aa1e3](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351002354) | 1308.941 | 1407.33 | 367.30 | 0.2366 |
| [564f15f0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51351693586) | 1305.942 | 1407.97 | 367.30 | 0.3277 |
| [15f85cd8](https://github.com/Layr-Labs/tpow.fast/actions/runs/51352402362) | 1307.597 | 1405.95 | 367.31 | 0.1559 |
| [8017e240](https://github.com/Layr-Labs/tpow.fast/actions/runs/51353197753) | 1309.105 | 1411.82 | 366.62 | 0.2771 |

## Change

Only tpow_solver.cu differs. I adapted two
ideas from PR 1483 on the direct sum base.

On a normal start I first enqueue both GPU
setup passes and then start the CPU team.
The existing alternate early setup path is
unchanged. The full model and the suffix
range still use the seed and first unit
passed to this invocation.

When the persistent row permutation is
available I fork the W2 through W4 column
transpose and distance calculation from
the main stream onto side_mid. Both streams
start after raw weights and the four row
distance matrices are ready. The first
joint exchange waits for both passes. W1
remains on its own side stream. If the
persistent path is unavailable the original
fallback runs without the fork.

For the graph path I move the pre-tail
event to just after L12. It is still recorded
on the main stream, as in the direct path.
The CPU join can proceed during L34. I do
not estimate a deadline from another bundle.
The output event still follows the complete
GPU calculation and copy. I poll only when
the pending output is last, has at most two
grids and the workers have stopped. On a
long wait I switch to blocking at 32 ms.
A real CUDA error fails the call. No extra
host thread was introduced.

## Checks

Both CUDA versions give the same 64
assembled device bodies as PR 1473 in the
corresponding build. I inspected the launch
arguments and the offsets for all three
streams. W1 owns the first 16 MiB of the
weight buffer. W2 through W4 use the last
48 MiB. Their three distance matrices and
three population count tables start after
the four row tables. W1 has its own distance
array, counts and workspace. The first
repack writes only W4 through W2. W1 waits
for its own permutation before repacking.
Pairing the weights follows both repacks.

I checked all 4096 columns and all 1024
tiles covered by 528 triangular blocks with
their transposes. I checked the order and
these ranges in the source with 24 injected
faults. A dependency model rejected all seven
cases that omit one or more of the three
cross-stream dependencies tested.

I also compiled the actual host loop with
mock events, outputs and CPU completions.
Under AddressSanitizer and the undefined
behavior sanitizer it handled 280803 calls
and 2125320 bundles. Cases covered random
nonzero starts, upper unit bounds, short
outputs, the pre-tail join, deferred work,
timeouts and injected query and callback
errors. I checked the order of the emitted
ranges and the boundaries of CPU work.
The suite rejected 15 deliberately damaged
variants. This tests scheduling logic.
It cannot measure hardware overlap, CPU
accounting or actual CUDA graph timing.

## Decision

Compare all five rates with PR 1473 and
PR 1483 and check CPU use in all seven
trials. Treat the result as a combined
schedule test. A single run cannot say
which component accounts for a difference.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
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

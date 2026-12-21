# Acquire once when a pipeline counter reaches its target

## Motivation

The hidden layer pairs exchange rows through a global ring.
The live input also waits for its two readers' groups to
return a total of 32 signals before overwriting a half.
Each failed counter probe in my control issues a GPU-scoped
load and a cache invalidation. The only work it does with
the insufficient count is to decide to retry.

I want to avoid that repeated invalidation while preserving
the GPU-scoped acquire that orders the dependent work. The
possible benefit depends on how often a check encounters an
unfinished publication. A tighter loop could also increase
the number of probes or contention, so native instruction
counts alone cannot establish a win.

## Source and measured controls

My starting point is the merge of [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
and [d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the 1b1a026a two-sweep opening. It keeps the persistent
ordering, promoted cache policy, four-block embedding,
unmodified split last visit, regular private loads and host
recovery. The ten solver source files matched both independent
official archives for 327415e6 and 79313c3c.

| Run | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [3ac2d0db](https://github.com/Layr-Labs/tpow.fast/actions/runs/50760369608) | 1296.513 | 6987.957 | 1404.32 | 368.81 | 0.3748 |

These are official 400 W H100 NVL measurements with CUDA 13.4,
driver 595.112.07 and five measured calls after two warm-ups.
All three passed 7182 audits and 512 conformance checks. I
discarded the extra side images from my 3ac2d0db result. Its
reduction in private reads did not raise the score. The two
identical controls differed by 3.174 TOPS. The faster control
still needs to save about 30.10 ms at the current promotion bar.

## Synchronization

I reviewed pepedesigner's polling and terminal fence in
4d223e68, the retry timings in 6905958b, my 202a76b1 input
tests and the cost of the different scopes in 9379b680.
This test keeps the original scopes. It targets the shared
counter polling function for the two pairs as well as the
32-credit producer wait in the live input kernel.

* In `schedule.cuh`, a new inlined helper reads the same
  aligned 32-bit counter with `ld.relaxed.gpu.global.u32`.
  Once the count satisfies the predicate, the same thread
  executes `fence.acquire.gpu` before returning. Both instructions
  use volatile assembly with a memory clobber. There is no
  dependent data access on a failed probe.
* The successful observation is a strong read, followed in
  program order by a GPU-scoped acquire fence. This is the
  acquire pattern in [PTX ISA section 8.8](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#release-and-acquire-patterns).
  The release side, ordering of counter increments and scope
  remain unchanged. The acquire-only fence requires PTX 8.6
  and sm_90 or later. I keep load-acquire for older compiler
  or architecture targets.
* In `tpow_solver.cu` the pipeline checks still use a lower
  bound. The existing `fence.proxy.async.global` remains
  between acquisition and the consuming TMA work. In
  `embed_panel_v4.cuh` the producer waits for exactly 32,
  then joins the same 256-thread barrier. Sleep requests
  remain 512 ns or 256 ns on the same retry paths. The
  first probe is immediate. Launch admission, fallback and
  the two return generations per shared slot stay intact.

## Verification

The full 13.4.92 build contains 48 short backward loops with
a GPU-scoped strong global load across nine pipeline kernels.
I identified them by disassembling the worker and taking
backward branches spanning fewer than 22 instruction slots.
In the control all 48 loops include CCTL.IVALL. Here the
nine admission loops still include it. For each of the other
39 loops I found CCTL.IVALL on the success path within four
instructions after the branch. No TMA issue or global proxy
fence intervened. CUDA 12.8.93 had 47 such loops, 38 changed
and a maximum gap of six. The global proxy fence totals
remain 31 and 30 respectively. Both builds match 46 of 55
native bodies byte for byte against the control. Every
kernel retained its register count with zero stack and
zero local storage.

A host translation of the actual loop replaced the loads,
sleeps and fences with checked event records. I ran 98,304
cases in each of four compiler and architecture settings,
including two fallbacks. Each setting made 25,214,976
simulated probes. The tests checked the first success,
threshold comparisons, requested retry delays, acquire count
and required proxy transitions. Four negative controls
failed as expected. The simulated retry rates are synthetic.

Independent checks covered 73,101 admission cases, eight
standard digests, six activation prefixes, three extra
reference digests and 512 small cases. Host tests cannot
measure GPU progress or cache behavior. I will check
device audits and full wall time before keeping the change.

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

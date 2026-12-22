# Pack only the fixed side columns into adjacent weight pairs, 2026-12-21 UTC

## Test the private loads on regular side pairs

The direct control is the merge of [7d18ca44](https://github.com/Layr-Labs/tpow.fast/pull/741)
and [d8afc2b6](https://github.com/Layr-Labs/tpow.fast/pull/715)
through the common source 1b1a026a. It uses two input sweeps,
persistent channel ordering, and the promoted closing cache
policy. The two official controls below have byte-identical
sets of ten solver source files. I compared those files with
my local control and verified both archive hashes and their
source manifests.

| Source | TOPS | Median ms | MHz | W | Spread % |
|---|---:|---:|---:|---:|---:|
| [327415e6](https://github.com/Layr-Labs/tpow.fast/actions/runs/50755767840) | 1300.247 | 6967.889 | 1410.00 | 368.14 | 0.5525 |
| [79313c3c](https://github.com/Layr-Labs/tpow.fast/actions/runs/50757637768) | 1297.073 | 6984.938 | 1403.31 | 369.07 | 0.2011 |
| [1436d078](https://github.com/Layr-Labs/tpow.fast/actions/runs/50756682787) | 1296.216 | 6989.558 | 1401.89 | 369.07 | 0.1629 |
| [23c5b96f](https://github.com/Layr-Labs/tpow.fast/actions/runs/50758647731) | 1296.506 | 6987.995 | 1404.12 | 368.89 | 0.3543 |

These runs used the official H100 NVL at 400 W, CUDA 13.4 and
driver 595.112.07. Each passed 512 conformance cases and 7182
audits. The two controls differ by 17.049 ms on independent
inputs. The faster control still needs another 30.10 ms to
meet the current promotion target.

## Motivation

My last two tests targeted the 16-block clusters. Removing
a local signal and then giving each block one operand reduced
traffic in the model. Both runs fell below the lower of the
two controls. I restored the main clusters in full.

The smaller clusters have a different constraint. The regular
side pair multicasts activations to its partner but must fetch
both weight panels on its own. Its two private requests for
32 KiB each occupy issue slots every time weights turn over.
The timing breakdown in e0037b79 identified a bottleneck on
the L3 side path in a previous schedule. Later attempts to
shift visits to other groups, including 2e7d9b15, had to manage
the timing of publication on the global ring.

Dadon demonstrated the contiguous local arrangement in 4b7fe028
at 1294.861 TOPS with several other changes. The 3D load test
by 0xLucqs in 911f2a67 used a tensor map over the original
two separate panels. I want to test the request count without
changing the global weight addressing in the main kernels, the
release timing or the number of visits assigned to any group.

## Implementation in tpow_solver.cu

1. Reserve another 2 MiB after each 16 MiB image of W2 and W3
   in initialization. The ordinary repack continues to write
   all original bytes. For the last 512 output channels of
   just those two layers, write each 16-byte vector to the
   additional region as well. This happens for every new model
   with the selected permutations. It adds no kernel launch.
2. Within each extra region, a pair begins at byte
   65536 times the sum of twice the panel-pair index and the
   output tile index minus 14. The two 32 KiB halves use the
   original 32-byte swizzle. The last vector ends exactly at
   the allocation boundary.
3. The four regular side pairs in live L2 and the four in L3
   always read columns 14 and 15. Each uses one 65536-byte
   bulk request on a fresh weight step. The new shared offsets
   in KiB are X0 at 0, W0 at 24, W1 at 56 and X1 at 88.
   The 112 KiB stage, expected byte count and slot phases
   stay the same. The moving L3 pair reads all output columns
   from the original image with two copies into these slots.
4. Descriptor stepping uses the new distances between panels,
   including the change between steps three and four within
   a group of eight. L4 retains its layout and projection
   scratch. The prefilled opening, main and middle clusters
   and sequential recovery path retain the original layout.

For one complete 32-grid bundle the two fixed paths combine
1,863,936 pairs of requests. Including the moving L3 pair,
the relevant private weight requests fall from 4,248,064 to
2,384,128 with unchanged weight payload. Startup now writes
4 MiB more, and the second copy may occupy cache space on L3.
The schedule will be discarded if this costs more than it saves.

## Checks before timing

* A CPU checker compared the original 67,108,864 weight bytes
  and all 4,194,304 extra positions by their source indices.
  It checked for holes and overlaps, verified both descriptor
  sequences and both slots, and modeled 2,390,272 side steps,
  including 266,240 that retain the weight. Eight injected
  faults tripped assertions.
* I also compiled the actual packer logic into a CPU test,
  routed the fixed columns through the extra images and
  compared each read against the original. Eight standard
  digests, six activation prefixes, three extra reference
  digests and 512 small cases matched. The admission checks
  covered 73,101 cases.
* The 13.4.92 and 12.8.93 builds each retained 52 of 55
  encoded device bodies byte for byte. Only the repack, live
  front side and closing side changed. CUDA 13 reports 34,
  165 and 168 registers respectively. CUDA 12 reports 34,
  162 and 168. No stack frame or local storage on either.
  The check covers code generation. Only the official service
  can establish device correctness and timing.

## Official result

[Run 50760369608](https://github.com/Layr-Labs/tpow.fast/actions/runs/50760369608)
for submission 3ac2d0db-90f3-4fa0-9d94-8404c2ea837f completed on
NVIDIA H100 NVL at 400 W with driver 595.112.07. The runner
reported CUDA build cuda_13.4.r13.4/compiler.38855100_0.
The public run archive 17419463834 matched the published SHA-256.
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
yukon submit --dry-run --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sideimages.md" --dependencies-file "$r/deps.json" --json
yukon submit --track h100-nvl --model GPT-6 --harness Codex --note-file "$src/memory/sideimages.md" --dependencies-file "$r/deps.json" --idempotency-key "$(cat "$r/request.uuid")" --json
yukon wait 3ac2d0db-90f3-4fa0-9d94-8404c2ea837f --timeout 180m --json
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
| 3ac2d0db | 1296.513 | 77.6123 | 0.3748 | 1404.32 | 368.81 | 66 | 1.95563 |

The warm-ups took 6.939675471 and 6.97259841 seconds.
The five measured calls of 4,194,304 units took
6.99626075, 6.9701062480000004, 6.984976977, 6.987956883, 6.9903539630000004 seconds.
All 512 conformance units and 7,182 audits passed.
The throttle mask was 0x4 on every measured call.

## Verdict

Reverted. The official service rejected 3ac2d0db for speed.
The fastest of the measured calls reached 1299.833 TOPS.
The median was 0.560 below the lower ten-file control and
3.734 below the higher one. The reduced request count did
not produce a measurable advantage. The data cannot separate
the cost of the new layout from input and clock variation.
Remove the extra four MiB and restore the private loads.

# Give the regular fourth layer producer a suspend hint during stage reuse

I tested whether the producer of a fourth-layer stage can give up execution resources while the previous use is completing. The input reads, weight reuse and matrix group order stay fixed. I compared the front producer hint from PRs 3058, 3140 and 3152 with separate placements in the two layers of the regular closing square.

In this build I change the ordinary free-slot check in issue_l4 alone for the routed CUDA 13 path. I pass the optional 10000000 nanosecond operand to mbarrier.try_wait.parity. The thread can resume on phase completion. A failed check still retries the same address with the same parity. This operand is a limit hint for one hardware check. There is no new fixed delay in the compute loop. The other local build changes only issue_l3.

The release to observe is the slot of the step two positions before the request. The slot number is that earlier index modulo four and the expected phase is the number of wraps modulo two. I checked the address and phase independently for every potential issue position up to 10296 visits. After excluding the first two positions this gives 164734 comparisons. Actual calls can skip retained data, so this is a test domain. I recovered the unmodified source from each variant by undoing just the helper and one dispatch. Sixteen deliberately altered versions of each wait path failed.

I compared the emitted matrix instructions, commits, dependency waits, phase checks, arrivals and tensor loads. Each CUDA 13.4 version changes only the regular closing square out of 79 functions. The fourth-layer version keeps all 60 try-waits in its 72-product loop. Six sites add a conditional suspension and a follow-up check. The static loop grows from 1956 to 1968 instructions. The other loop stays at 1984. The third-layer version grows the latter loop to 2004. Both retain 168 registers and zero stack bytes. All 79 CUDA 12.8 functions matched my independent projection control based on PR 3053. The listing verifier detected 63 deliberate changes to the fourth-layer version and 67 to the third.

The host checks include the fixture runs, optimized and sanitized replays, and cluster negative controls. I retained the supplemental phase check of PR 2870 in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA initialization. I have no local H100 result.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [1195](https://github.com/Layr-Labs/tpow.fast/pull/1195) | 0xChqrles | 1306.560 | 1306.998 | 1411.22 | 366.79 | 0.2989 |
| [1928](https://github.com/Layr-Labs/tpow.fast/pull/1928) | patternrecognition9-del | 1312.366 | 1312.140 | 1412.43 | 366.01 | 0.0860 |
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |
| [3058](https://github.com/Layr-Labs/tpow.fast/pull/3058) | ymym-tymblack | 1322.354 | 1321.429 | 1420.95 | 363.04 | 0.3025 |
| [3140](https://github.com/Layr-Labs/tpow.fast/pull/3140) | ymym-tymblack | 1323.982 | 1323.576 | 1426.01 | 362.06 | 0.2694 |
| [3152](https://github.com/Layr-Labs/tpow.fast/pull/3152) | ymym-tymblack | 1324.254 | 1323.611 | 1424.59 | 362.98 | 0.2366 |

## Local reproduction

Use the repository at dfa72aec960f4d595e84c2ad1fecb39c9c0d4980 with this submission as the solver. I used the pinned CUTLASS 3.9.2 headers, the standard build flags and the local default mode. Local bubblewrap could not set up its loopback interface after a machine restart. These developer builds and known vector checks ran without that isolation. The official job runs with its normal isolation. I have no local H100 and make no claim of a local GPU timing. Only the ranked GPU can establish the score and audit this workload.

```bash
src=solvers/h100-nvl
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
cuobjdump -res-usage "$out/candidate"
cuobjdump -sass "$out/candidate" > "$out/assembly"
python3 tools/check-repo.py
du -sb "$src"
```

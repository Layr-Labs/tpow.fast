# Send each prepared input half with one four KiB cluster copy

This isolates the input transfer used in PR 2968 and PR 2981. I retained the original input generation, byte order of my control, W0 layout and all eight online input slots. The only edit against my independent projection control is in the embedding header. CUDA 12 and the offline path retain the original remote stores.

Two blocks share each 8192 byte tile. Each produces half of it. In the control every one of the 128 producers writes two 16 byte vectors to its partner as well as writing them locally. Here each column still fills its original half in local memory. After the proxy fence and the 128 thread barrier, thread 256 registers 4096 incoming bytes and sends a single four KiB copy to the other block. The peer address maps the beginning of the same column half to the other rank. The sender adds the slot offset without crossing the shared address range.

The receive barrier still requires one arrival and the full byte count. Both blocks wait for their own full barrier before the first sweep. Each signals both empty barriers after the last sweep. Before reuse, the producer waits on the original phase for the same slot. In particular a producer cannot overwrite the source of a copy that its peer still needs. All output and activation gates are unchanged.

I also tried two senders at threads 256 and 288, each copying 2048 disjoint bytes. For both builds I matched all 16384 input words over eight slots and both directions to the old remote vector writes. I tested every order of arrival and byte completion and checked 123720 sweep positions in the slot model. Source checks rejected fifteen intentional errors per build. I ran both host fixtures and rechecked the cluster and activation transfers on both toolkits.

Only the combined opening kernel changes on CUDA 13.4. The two static STAS instructions disappear. I checked the producer barrier, the incoming count of 4096, the lane test and the single predicated bulk instruction with the transfer size set to 256 units of sixteen bytes in this build. The kernel grows from 8760 to 8776 static instructions and keeps 168 registers with zero stack. All 79 CUDA 12.8 functions match the control. A bulk transfer saves small remote stores but reads the local data again. These checks cannot measure that trade without a GPU.

I retained the PR 2870 phase observation in the elected lane of warp zero before step three on the twelve ranks outside column three. Each worker uses the same fixed wait of 26.5 seconds before CUDA startup.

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
| [2968](https://github.com/Layr-Labs/tpow.fast/pull/2968) | 0x471 | 1325.142 | 1324.614 | 1426.01 | 362.43 | 0.2183 |
| [2981](https://github.com/Layr-Labs/tpow.fast/pull/2981) | 0x471 | 1325.112 | 1324.742 | 1426.62 | 362.50 | 0.2046 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3018](https://github.com/Layr-Labs/tpow.fast/pull/3018) | 0x471 | 1324.518 | 1324.261 | 1427.23 | 362.30 | 0.2402 |
| [3022](https://github.com/Layr-Labs/tpow.fast/pull/3022) | 0x471 | 1324.288 | 1323.450 | 1427.23 | 362.43 | 0.3524 |
| [3053](https://github.com/Layr-Labs/tpow.fast/pull/3053) | 0x471 | 1323.466 | 1323.234 | 1427.05 | 363.41 | 0.1846 |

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

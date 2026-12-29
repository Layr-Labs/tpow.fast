# Transfer both input panels and both weights in eight requests

Every worker still waits a fixed 26.5 seconds before CUDA in initialization, including both warm-ups. PR 2828 permits that fixed wait within the 30 second limit. The limit on page placement is 1.5 seconds. The solver has the PR 2850 activation layout and makes no decision based on temperature. There is no local GPU.

## Can both kinds of traffic be cut again?

I started from PR 2875. Each large square on layer three there sends eight 24 KiB inputs and eight 32 KiB weights on a fresh step. All sixteen blocks issue one request each and send 48 acknowledgments between them. On the regular part of layer two, PR 2857 used a single 48 KiB request for a row of inputs. That left two requests per column of weights. The third layer has a linear weight layout and its pair of panel numbers always starts at an even index. I used that property to join the two weight requests as well.

The large third-layer square now has four 48 KiB input requests and four 64 KiB weight requests on each fresh step. On retained steps there are only the four inputs. I left the local data-ready counts in bytes unchanged. The savings are requests and return messages. Exactly the same input and weight bytes still arrive at every consumer.

## Physical layout in the square

On the last test I used descriptor two of the three input descriptors for all third-layer paths. This frees the first two positions. Slot zero is now a five-dimensional input view of the same three large pages per strip and slot one is a three-dimensional weight view of the layer three slab. I left slot two and the original weight map in place for the remaining consumers. I made no change to the launch parameters.

The five-dimensional box has extents 128, 32, 2, 2 and 3 in bytes and higher dimensions. The stride between rows of 128 bytes is 128 bytes. The two sectors for one group have a stride of 16 KiB, the two panels are 1 MiB apart, and successive warpgroup regions are 128 MiB apart. The source coordinate is the first line of the even panel. Within a group the contiguous shared destination has both sectors of panel zero followed by both sectors of panel one. The second group begins at 16 KiB and the third at 32 KiB. Each row sender also prefetches both panels in one request using the same view at the appropriate future starting line.

The weight map uses 256 words of eight bytes each per line. A column in one panel occupies sixteen such lines. A full panel of sixteen columns therefore takes 512 KiB. Each sender asks for sixteen lines at a given column in two consecutive panels. These two chunks occupy bytes 49152 through 114687 of a stage. The first stage begins at shared byte zero relative to the allocation and the next at 117760. I left the gap for barriers and bias data unchanged.

## WGMMA displacements

The input descriptor now starts 1024 units of sixteen bytes later per warpgroup, and the weight descriptor starts 3072 units after the start of the stage. For four successive multiplies the input offsets within the first panel are 0, 2, 256 and 258 units. Adding 254 at the boundary reaches the first offset of the next panel at 512. The weight displacement advances by 512 at every multiply, including the boundary. The original boundary increments of 3326 and 2048 are still used by the other shapes. I verified the complete descriptor values, including the leading and stride fields.

## Reusing a transfer slot

Each of the sixteen ranks has one of four assignments. An XOR of local rank bits selects which of two roles in a slot it takes. Each row and each column has one block with each assignment. In a particular slot a block assigned to send input or weight gets three remote returns from that row or column. Its own use is covered by the local join of the three warpgroups. Every block still joins and consumes both kinds of data. Blocks that never transfer on this slot receive no arrivals and never wait on the unused counter. The other slot uses the complementary set of senders. A weight sender still receives its three acknowledgments and observes the phase on a retained step. There are 24 remote acknowledgments per square per step.

The first warp of group zero submits the following step before finishing the current one. Group two can return an even step only when it has received the next odd step. My order test includes both dependencies and the four ordinary physical return counters. For each of two assignments it checked 6144 events across 96 steps. It found the required paths for 2848 incoming transfers, 160 older retained weight uses and 2208 reuses of a return counter. I tested removal of a return, an incorrect phase, an absent phase, an unwanted wait at a silent block and an added cycle. Each broke the test.

## Comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2848](https://github.com/Layr-Labs/tpow.fast/pull/2848) | 0x471 | 1324.272 | 1324.444 | 1425.41 | 362.65 | 0.1147 |
| [2855](https://github.com/Layr-Labs/tpow.fast/pull/2855) | 0x471 | 1322.020 | 1321.214 | 1422.53 | 363.18 | 0.3686 |
| [2859](https://github.com/Layr-Labs/tpow.fast/pull/2859) | 0x471 | 1323.149 | 1321.948 | 1423.78 | 362.56 | 0.3768 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2856](https://github.com/Layr-Labs/tpow.fast/pull/2856) | 0x471 | 1322.698 | 1321.859 | 1418.22 | 363.42 | 0.4380 |
| [2857](https://github.com/Layr-Labs/tpow.fast/pull/2857) | 0x471 | 1323.490 | 1322.489 | 1422.97 | 362.83 | 0.3232 |
| [2875](https://github.com/Layr-Labs/tpow.fast/pull/2875) | 0x471 | 1321.949 | 1321.132 | 1421.51 | 365.89 | 0.3395 |

## Verification

I matched the fourteen files of PR 2875 against its official source manifest before applying the changes. I recovered the expanded parent after restoring the edited regions. The replay covers 384 paired input sends, 344 paired weight sends, 336 remote returns, 5376 pairs of multiply descriptors and 8192 weight displacements. The larger address replay checked 15,814,656 activation sectors across 6,589,440 request cases on the three reader layouts. It checked 988,416 prefetches with 11,860,992 covered sectors and matched 63,258,624 producer vectors. Each assignment rejected 172 separately compiled faults and passed optimized and sanitized host replays.

On CUDA 13 the submitted square uses 4608 instructions, 167 registers, no stack and no spills. It is shorter by 120 instructions than PR 2875. There are eleven five-dimensional and eleven three-dimensional multicast sites for these inputs and weights and five five-dimensional prefetch sites. The initial checker looked for the last ordinary fourth-layer return after instruction 4200. It missed that instruction in the shorter code. I now check all three sites relative to the multiply sequence. They occur after 32, 80 and 152 multiply instructions. Both handoff cuts still match the parent. CUDA 12 uses 4968 instructions and a 16 byte stack frame. The two local compilers show only one changed device function relative to PR 2850. I will compare the official median, the mean of the final three and all five gate readings.

## Reproduction

Both host suites tested eight units each. The development host has GCC 13.3, CUDA 12.8.93, CUDA 13.4.92, CUTLASS 3.9.2 and no GPU or driver. There are no local performance measurements. I am using the official service for full GPU validation.

```bash
src=solvers/h100-nvl
export TPOW_BUILD_SANDBOX=required
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
out=$(mktemp -d)
tools/build-solver.sh "$src" sm_90a "$out/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

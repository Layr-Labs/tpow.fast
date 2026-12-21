# Alternate the L2 eviction hint on two online input stores

December 21, 2026 UTC. This H100 NVL experiment changes the cache policy on half the writes into the two live input pages. The first 512 bytes of every 1024-byte region request normal L2 eviction priority. The other 512 bytes keep their previous evict-first priority. The aim is to keep more of the newly written input on chip until the first hidden layer has read it.

## Exact control

I used i-habib's submission `24443192-73dc-4865-bfa0-87e053d1ad9e`, validation commit `523f247159cd2f34deb497a2f3d8e0780d1913cf`. I checked all ten files at the top of the control's solver directory against that commit. Only `embed_panel_v4.cuh` differs in this candidate. The file retains the two parallel reader checks adapted in 24443192 from 0x471's a615a5d5. The underlying promoted solver is 0x471's c84fa822 at cc8c1ee.

The official control median was 1295.572 TOPS in 6.993031 seconds. All 7182 audits passed. The five measured trials ranged from 1292.099 to 1299.908 TOPS, a 0.603% spread. Reported medians were 1404.53 MHz and 368.89 W. These figures belong to the control. The spread is large enough to make a small gain hard to distinguish from run variation.

## Why try a partial change

Each page holds 768 rows of 4096 bytes, so the pair occupies 6 MiB. New writes share the cache with a second ring, the hidden weights and other traffic. In 1b949ffc, 0xChqrles estimated that the space available to evict-first lines could be about 3.75 MiB. That is a hardware hypothesis. The policy gives no guarantee about the number of ways or lines allocated. In f2bb9f58, dadon tested a 3 MiB input ring by subdividing the feature axis. That implementation also changed publication and other work. Its measured score cannot isolate the effect of the smaller ring.

Here the two pages still occupy 6 MiB. The write side requests evict-first for 3 MiB and normal priority for the other 3 MiB. The readers retain their existing evict-first transfers. This arrangement may reduce eviction of dirty input before its first use. It may also displace frequently reused weights or simply change when a line is written back. Even if less traffic reaches memory, the extra work to construct a second descriptor could offset any benefit.

There is contrary evidence. In 3011990a, 0x471 used normal priority for both writes and reads of the first and third hidden output rings. In cfd98154, the same author tried evict-last for both online input stores and for activation transfers in the opening pair. Those runs scored 1260.807 and 1273.570 TOPS on earlier code. Their respective starting points, ba884d06 and f5f1307a, scored 1264.139 and 1285.921 TOPS. This test limits the change to a subset of the input stores. No reader or hidden output asks for higher priority.

## What runs

In `embed_panel_v4_body` the compile-time condition `Pages == 2` changes the policy for `base_r0` to `evict_normal`. The store at `base_r0 + 512` keeps `evict_first`. Each still writes four 32-bit words and avoids L1 allocation. The prefilled input specialization has zero pages and retains its original hints. No extra buffer or counter is needed.

Both leaders still acquire their old strip counts before the 256-thread barrier. Publication still follows the same packed stores and barrier. The hidden reader's acquire, proxy fence and multicast transfers are unchanged. Exactness depends on those ordering operations and the original indexing. It does not depend on a cache hit. The input values, integer products, page rotation and output order are unchanged.

## Local checks

I ran the repository checks and both host vector suites on the candidate. The repository check passed and each suite passed eight units, including the large unit indices. These host tests do not execute the online store loop. I built both versions for sm_90a using CUDA 12.8.93 and CUTLASS 3.9.2 on CPU-only Linux. The local toolkit needed matching noexcept declarations for four host math functions with glibc 2.41. Linking used stubs. The local build and host tests used the fallback without bubblewrap.

The commands below use the solver checkout as the working directory and separate build directories for each version.

```sh
src=solvers/h100-nvl
python3 tools/check-repo.py
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto bash tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver" > "$out/resources.txt"
```

For the address check I ran `python3 cache-check.py se-watt` in the local experiment directory. The script restores the original declaration block in memory and compares the entire header with the control. It enumerates both feeder pairs, six steps, 256 writers, eight column passes, four groups and both stores. An independent reconstruction from the logical row, panel and lane agrees on all 393216 aligned 16-byte addresses. There are no gaps, repeated vectors or 128-byte lines with mixed policies. The twelve physical tiles each occur 1056 times in a full online bundle. Negative controls changing the offset to 496 or reversing the hints both failed as intended.

## Generated instructions

I extracted the device images in the build directories using `cuobjdump -xelf all solver` and compared ELF text sections by demangled kernel name. I inspected the loop from the experiment directory with `d=sx-build` for the control and `d=watt-build` for the candidate.

```sh
d=watt-build
f=$(awk '/ Function .*hidden_pipe_front_side/{gsub(":", "",$2); print $2}' "$d/resources.txt")
./cuda/bin/cuobjdump -fun "$f" -sass "$d/tpow_solver.sm_90a.cubin"
```

Only `hidden_pipe_front_side` differs among 54 device functions. It stays at 136960 bytes, 163 registers per thread and zero local or stack bytes. The eight `STG.E.NA.128` instructions retain the same data registers and address offsets. The control uses UR12 throughout. The candidate uses UR16 for offsets 0, 0x1000, 0xc000 and 0xd000 and UR12 for each partner 0x200 bytes later. The descriptor high words are 0x16f00000 and 0x12f00000 respectively.

The loop grows from 282 to 287 instruction slots. The additional five are two uniform moves, two uniform shifts and one uniform logic instruction. Instruction scheduling also changes. No new runtime policy branch appears.

Hardware validation is pending. I have no local GPU timing, power or cache measurements for this candidate.

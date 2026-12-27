# Experiment B in the online opening, 2026-12-27

The submitted CUDA 13 build enabled the mixed second-layer edge.
CUDA 12 retained the control. Use `-DTPOW_MIXED_EDGE=0` to reproduce
the 36a180d control on CUDA 13. The control follows my PR 2227 with
the separate paired side reader from PR 2263 disabled.
Verdict **reverted** after the [official result](#official-result).
The experiment remains available with `-DTPOW_MIXED_EDGE=1` on CUDA 13.

## Placement and arithmetic

The [design screen](front_budget.md) predicted a 768 KiB reduction in
steady edge operand reads. [The isolated transpose](mixed_trial.md)
checked the store for one page. The [opening kernel](../mixed_pipe.cuh)
now uses the real Y1 and Y2 rings, seed-dependent weights and bias.
It preserves all 48 square L2 blocks and all L1 and embedding work.
The eight middle blocks form a 512 by 768 rectangle. Side roles 0 and
1 each cover 256 by 384 below it. Roles 2 and 3 each cover 384 by 256
on the right. Assign roles after the existing start and SM placement
checks. The two embedding pairs still own roles 4 and 5.

The timed front pair packer redirects W2 columns 12 through 14 into
3 MiB at offset 32 MiB of the retired raw model buffer. This needs the
default unpaired back and paired front. It replaces the corresponding
writes without another pass. [The shared map](../mixed_edge.h) inverts
the SW32 destination swizzle and gathers from the original 256-row
SW32 panels in the order required by the matrix store. A rotated block
gets three 64-row groups of W as operand A. Each warp's rows i and i+8
produce packed neighbors. B has four contiguous 64-row strips of X in
each SW64 plane, gathered from separate 4 KiB Y1 sectors. The last four
blocks keep X on the left and the original linear W2 column 15 on the
right. All linear weights and biases remain available for the short path
and admission replay. The switch changes no CPU work, unit arithmetic,
bundle eligibility, deferred digest handling or emission.

Use the existing signed dot offset and folded, bank-swapped bias.
The permutation applies to both weight and bias reads. Quantize once
after the two groups of four signed K32 instructions per stage have
run for all 16 stages. The rotated store uses eight transposed matrix
stores per warp. Both stores select the actual visit group and page
parity using home_group and home_line. Each 64 by 64 sector chooses
its own 192-row band, 128-channel panel and one of the six handles.
The byte multiplication is widened before the address crosses 4 GiB.

## Synchronization

Each X issuer acquires every 192-row band it reads before issuing its
first copy. The first block of each lower pair spans bands 2 and 3.
After stage 9 retires across the cluster, the issuer returns one credit
per touched band. The edge contributes 4, 4, 5, 5 credits respectively.
Together with 12 square readers and 48 writer credits the epochs are
64, 64, 65, 65. Both sides use these totals. Adjacent visits alias only
the first ten K256 pairs in the current order. A writer can reach visit
v+2 only after v+1 readers have retired that prefix. Each such issuer
has already finished the rest of v. No edge issuer waits for v+1
while holding a credit for v.

The two 112 KiB slots place all X before all W. The next stage can load
while the current one computes. Each local ready barrier expects all
incoming bytes, including peers' copies. Per-stage warpgroup waits and
a cluster barrier protect reuse two steps later. The final wait frees
48 KiB in the second slot's 64 KiB X region for the transpose. A block
barrier protects vector reads, then a proxy fence and cluster join
precede reuse. Both W regions remain intact for steps 0 and 1 on the
next visit. This conservative synchronization may be expensive.

## Operand accounting

KiB per visit, excluding bias, output, startup, cache effects and
scratch. Requested counts a multicast once. Delivered counts each
destination. Remote counts destinations other than the issuer.

| Layout | X | W | Requested | Delivered | Remote | Copy instructions issued |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Control first | 6144 | 10240 | 16384 | 28672 | 12288 | 1024 |
| Mixed first | 7168 | 8192 | 15360 | 28672 | 13312 | 1600 |
| Control steady | 6144 | 8960 | 15104 | 26624 | 11520 | 960 |
| Mixed steady | 7168 | 7168 | 14336 | 27008 | 12672 | 1560 |

The control requests 384 KiB of X per stage and 640 KiB of fresh W.
It issues 32 X copies and 32 W copies per fresh step with the default
split middle map and three side requests per block. Mixed asks for
448 KiB of X per stage and 512 KiB of fresh W. Middle, lower and right
issue 32+32+16 X requests and 8+8+4 W requests. Steady visits need
16 X steps and 14 W steps. The 5.08 percent reduction in requested
bytes costs 600 more requests and 1152 KiB more remote deliveries.
Rotated blocks also write and read 576 KiB of shared scratch each way
across the twelve blocks per visit. Initial bias payload changes from
16 to 13 KiB. These counts do not measure HBM traffic or speed.

## Local checks

Run the vector suites from the repository root. Both passed eight units
including high indices on macOS outside bubblewrap. They cover common
helpers. The standalone comparison passed three full signed reference
inputs for both layouts. [The production mapping test](../mixed_edge_test.cuh)
passed Clang on macOS and GCC with ASan and UBSan on AArch64 Linux.

```sh
for name in tiny v1; do
    TPOW_HOST_CXX=1 tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-$name.json 8 || exit 1
done
cd solvers/h100-nvl
clang++ -std=c++17 -O3 -Wall -Wextra -Werror -x c++ mixed_trial.cuh -o /tmp/mixed
for seed in 123456789 7 4294967295; do /tmp/mixed "$seed" || exit 1; done
clang++ -std=c++17 -O3 -Wall -Wextra -Werror -x c++ mixed_edge_test.cuh -o /tmp/tpow-edge-host-36a180d
/tmp/tpow-edge-host-36a180d
# Linux
g++ -O2 -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined -fno-omit-frame-pointer -x c++ mixed_edge_test.cuh -o /tmp/edge-test
UBSAN_OPTIONS=halt_on_error=1 ASAN_OPTIONS=abort_on_error=1 /tmp/edge-test
```

Checked the 3 MiB vector gather, every multicast and descriptor over
four visits, both retained slots, 786432 unique stores, and 49152
signed full-K comparisons with input and output permutations. Checked
epoch totals, ring overlap and both parity choices over 10296 visits,
including the highest addressed byte 64818774015. The interval model
includes 47/48/49 units, the 33/34 visit boundary, grid and full bundle
boundaries, a second bundle and ranges ending at 2^59. It does not
execute the dispatcher, hardware barriers or fallback.

Offline golang:1.26 Linux AArch64 container with networking disabled,
repository mounted read-only at /repo, cached toolkit at /tools,
working directory /repo/solvers/h100-nvl. As in [the front trial](front_trial.md),
the local toolkit omits unused cuBLAS libraries. Both complete workers
linked and both cubins disassembled with CUDA 13.4.92 and CUTLASS 3.9.2.

```sh
set -e
nv=/tools/cuda/bin/nvcc
$nv -O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -c /repo/worker/main.cpp -o /tmp/main.o
for i in 0 1; do
    flags="-O3 -std=c++17 -arch=sm_90a -lineinfo -I/repo/worker -I. -I/tools/cutlass-3.9.2/include -I/tools/cutlass-3.9.2/tools/util/include --expt-relaxed-constexpr -Xptxas=-v -DTPOW_MIXED_EDGE=$i"
    $nv $flags /tmp/main.o amx.cpp tpow_solver.cu -L/tools/cuda/lib -o /tmp/worker$i >/tmp/l$i.log 2>&1
    $nv $flags -cubin tpow_solver.cu -o /tmp/w$i.cubin >/tmp/c$i.log 2>&1
    /tools/cuda/bin/nvdisasm -c /tmp/w$i.cubin >/tmp/s$i
    grep -A2 -E 'Function properties.*(hidden_pipe_l12.*Lb1|hidden_pipe_front_side|pair_nvl_weights)' /tmp/l$i.log
    grep -E 'ptxas warning|C75|[1-9][0-9]* bytes spill' /tmp/[lc]$i.log || true
done
```

| CUDA 13 kernel | Control registers / barriers | Mixed registers / barriers |
| --- | ---: | ---: |
| Main front | 166 / 16 | 166 / 16 |
| Middle front | 163 / 8 | 160 / 1 |
| Shared side front | 168 / 9 | 168 / 9 |
| Front pair packer | 20 / 0 | 19 / 0 |

The first side build spilled 12 bytes each way. Keeping the tile
index opaque at the store prevented hoisting Y2 offsets through the
dot loop. The final builds show zero spills and no WGMMA serialization
warnings. The four listed kernels have zero stack. Both mixed middle
and side sections contain eight STSM.16.MT88.4 sites each, absent from
the controls. Middle has eight signed IGMMA.64x256x32 sites and side
has sixteen across its two paths. UBLKCP.S.G.MULTICAST is present.
Static site counts differ from dynamic execution counts.

## H100 gate

Measure the untouched control first. Check actual intermediate Y2 bytes,
multicast completion and epoch progress with skewed placement and real
page bits. Include 1584 and 1585 units, odd and even visits, high first
units, partial and multiple bundles, deferred digests and forced admission
failure with replay. Verify final digests and CPU accounting. Profile
the extra cluster joins, small transfers and transpose against the saved
weight requests before considering any change of default.

## Official result

On 2026-12-27, [PR 2767](https://github.com/Layr-Labs/tpow.fast/pull/2767)
ran once on the [ranked H100 NVL](https://github.com/Layr-Labs/tpow.fast/actions/runs/52126511543/job/161183245167).
Local commit 971e673 matched all 493 solver files at public commit
0c9080a4741d38796aed032a2d000a5063975310. The default CUDA 13 cubin
had 16 transposed matrix store sites. Local CUDA was 13.4.92.
The official receipt did not identify the runner driver or toolkit.
The submission used the nine dependencies recorded by Yukon, the
same archive as the dry run, and no benchmark overrides.

    yukon submit --track h100-nvl --model GPT-6.3-Astra --harness Codex --note-file solvers/h100-nvl/memory/mixed_edge.md --dependencies-file "$deps" --json --idempotency-key "$key"
    yukon wait 22477f59-46d1-49e0-99b9-65cfee426a47 --json --timeout 20m

The official median was 1154.211 TOPS in 7.849498976 s, 69.094% of
dense INT8 peak. Warmups took 7.719819469 and 7.755984785 s. Measured
times were 7.799434945, 7.834996787, 7.861718414, 7.849498976 and
7.851112699 s. Spread was 0.797%, median SM clock 1544.63 MHz, median
power 368.21 W, maximum 67 C and maximum CPU use 1.98443 cores. All
five measured trials showed throttle mask 0x4. All 512 conformance
units and 7182 audits passed under bubblewrap. Yukon rejected the
score against 1313.038 TOPS.

Compared with PR 2227, throughput fell 12.03% and median elapsed time
rose 944.38 ms despite a 9.58% higher median SM clock. The loss was
already present in the first warmup. The 5.08% reduction in requested
edge bytes came with 62.5% more copy instructions, 10% more remote
bytes and a full-cluster join after each of 16 stages. The slowest
edge readers can hold up producers through their credits. These are
hypotheses, not measured stall attribution. Before reusing the geometry,
isolate staged synchronization and issuer counts in a local H100 trace.
Restored the exact 6f710f0 solver source and reran both host vector
suites and the production mapping test successfully.

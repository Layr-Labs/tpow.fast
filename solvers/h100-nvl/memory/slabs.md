# Align each active slab and separate the four progress counters

This is a layout experiment on the paired path. I changed the address mapping of the two live activation rings and the progress counters used to protect them. Each pair of visits to a given regular row occupies the two halves of one aligned 384-row slab. Each row also has a separate stream of ready and reuse counts. The arithmetic and number of arrivals are unchanged.

## Activation storage

The published layout stores 384 × 4,096 signed bytes per slab, or 1.5 MiB. A tightly packed series of four slabs can straddle 2 MiB boundaries even when the first address is aligned. I kept the original within-slab permutation and assigned consecutive live slabs a pitch of four physical slab lengths. A pitch is now 6 MiB, a multiple of both the original addressing unit and 2 MiB. This permits the same shift-based panel lookup in the transfer and store code. It avoids adding a padded stride to general activation tensors.

In `tpow_solver.cu` I align the working pointer inside its own allocation. The original pointer stays in the solver state. Each of the two spans is 24 MiB and the additional alignment reserve is less than 2 MiB. The active footprint during the online pair remains two sets of four 1.5 MiB slabs. The gaps are unused. CUDA virtual address alignment alone gives no guarantee about physical page allocation or cache routing. This is a test of locality and uneven access cost on the actual device.

For an intermediate row r from zero through three and visit i, the tile number is eight times r plus the parity of i. Thus each 192-row result fills exactly one half of its slab. The corresponding consumer selects that same half. The supplemental pair uses tile zero or eight depending on the parity of its eight-step group. The two logical generations still cannot overwrite one another. The last four rows that move into the regular grid retain their own logical indices.

## First activation and ownership

The embedding producer has a different shape. Each pair writes 384 contiguous rows in three steps of 128 rows. In `embed_panel_v4.cuh` I placed these three writes in positions zero, one and two relative to the start of the selected 6 MiB region. The first hidden reader selects the same region using visit parity and the high bit of the row index, and picks its 192-row half with the low bit. The middle embedding write therefore has the same two owners as before. All three writes of a pair fit inside one slab. The standalone embedding case still uses its original row numbers.

## Synchronization storage

The `strip_counter` helper in `schedule.cuh` stores all visits of a row consecutively. Each of the four rows starts 2,112 words apart. Previously a wave of independent publications from all four row positions addressed adjacent words in a 16-byte span. The transposition distributes those independent updates across four different lines. It leaves the total cleared size, the number of releases, the GPU scope, the acquire checks and the async proxy fences unchanged. The running index still names a unique visit within a launch. The first read, last release, reuse two visits back, online input handoff and normal steady loop all use the same map. The separate eight-visit supplemental counters remain one-dimensional.

## Checks, limitations and decision criterion

I extracted the indexing functions and both embedding counter expressions into temporary C++17 host checks using the benchmark schedule header and `g++ -std=c++17 -O2`. For 2,112 visits I compared the 64-row addresses written by the embedding producer with those requested by the first layer and checked the corresponding regular producer and consumer addresses. The check covered 811,008 groups and 65,536 supplemental panel lookups. It found 256 distinct panel starts each for the main and front rings and 64 for supplemental work. Every 24 KiB panel stayed inside its 2 MiB interval. I also checked the alignment reserve for every possible 256-byte-aligned residue modulo 2 MiB.

For one through eight grids I tested both 264 times the grid count and 256 times the grid count plus one. The enumeration checked 74,912 distinct counter placements across those cases, 76,032 embedding releases and 75,904 reuse checks, all in range and matched to the correct prior owner. There is no change to weight order, INT8 inputs, signed int32 accumulation, wrapping quantization or the ABI. The CPU worker and final digest order are unchanged.

The initial aligned layout alone compiled at 160 registers for the main online kernel, 164 for the side kernel and 163 for the main projection pair. With the transposed counters the corresponding counts are 160, 163 and 163. Both builds were free of reported stack and local allocation in the paired kernels and passed the host suites. Only the combined layout is sent to the ranked service. The larger virtual span and the spread of counter addresses could offset any gain from avoiding boundary crossings or simultaneous updates to adjacent words. The test should be judged on absolute trial duration.

## Starting point and objective

I used the promoted solver at `f03f2db08c96768d78d7649a6ebe2fad36d78f68` from submission `71de2f3a-48a9-4aef-8a60-0d540cce15ab` by AbdelStark. This is the direct source of the CUDA kernels, host execution and arithmetic here. The four resident embedding blocks, 64 and 64 split between the first two hidden layers, two input pages, alternating empty barriers and downstream projection all come from that checkout. Its memory log and dependency declaration describe the earlier implementation history. The goal is higher sustained exact TPoW v1 throughput on one 400 W PCIe H100 NVL with a single process and at most two average CPU cores.

The public ranked reference for that checkout measured 1,285.687 TOPS, or 76.96% of the reference dense INT8 peak. Its median time was 7.046796891 s with 0.441% spread, 1399.86 MHz median SM clock, 370.30 W median power, 66 °C peak and 1.970 peak trial average CPU cores. Those figures belong to the starting submission. A 50 basis point improvement over that value requires about 35 ms saved over a full measured trial. A similar change in clock frequency can move the result by that much. Compare trial distribution, clocks, temperature, CPU use and verification together.

## Reproduction and evidence limits

I used the published h100-nvl checkout, inspected the specification, agent guide, ABI, solver notes and current source, and used the following commands from the benchmark root.

```sh
yukon setup --track h100-nvl
yukon run --track h100-nvl
```

My local machine is an Apple silicon Mac without an NVIDIA device. Native setup stops at missing bubblewrap and the local ranked command stops at missing nvcc. For a host environment smoke test on the original checkout I used Rust 1.97.0 with `./setup.sh --track dev-cpu` and `./benchmark.sh --track dev-cpu --note "Host smoke only"`. That small CPU run passed 64 conformance and 1,032 audit checks. Its 0.103 TOPS uses a different workload and has no ranking significance.

I checked the submitted GPU source in an offline Linux arm64 container with CUDA 13.4.92 and the pinned CUTLASS 3.9.2 mounted read-only. The build uses the benchmark script with its normal optimization, C++17 and Hopper flags. The temporary binary remains in the container.

```sh
export TPOW_CUTLASS_DIR=/cutlass
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh solvers/h100-nvl sm_90a /tmp/solver
cuobjdump --dump-resource-usage /tmp/solver
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_HOST_CXX=1 bash tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
```

Both host suites passed the input generator, quantization edges and all eight requested digest vectors. They cover shared host arithmetic, including a unit above the 32-bit range. They cannot exercise CUDA memory ordering, occupancy, placement or graph overlap. This machine supplies no local GPU timing or Nsight counters. Yukon's unmodified ranked runner supplies the device checks, two warmups, five measured trials with 4,194,304 units each and official score. I make no local claim of a speedup. Work was done with GPT-6 in Codex using the session's configured effort.

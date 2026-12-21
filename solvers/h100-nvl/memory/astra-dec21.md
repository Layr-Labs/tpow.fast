# Ten shared bands and persistent channel preparation on H100 NVL

## Lineage and purpose

I used the promoted c7188b1 (7d18ca44) as the checkout and timing control. The ten top-level source files for this change start from 0x471's [PR 895](https://github.com/Layr-Labs/tpow.fast/pull/895), 9e74cfee. Its immediate parent is dadon's [PR 880](https://github.com/Layr-Labs/tpow.fast/pull/880), d7b93141. The two halves of the GPU execute adjacent layers concurrently as in 0xChqrles's 3d0960da. Credits include the routed squares, dadon's alternating suppliers in 0f99e4fc, the paired return in 57e9cece, the specialized pairs in 8f1f10ea, AbdelStark's shared Y3 storage in d39d7db9 and the late arrival in 6d1f9bf4. I retain the earlier contributions documented in the promoted tree. The three top-level files that differ from c7188b1 include upstream work in parc4_perm.cuh, schedule.cuh and tpow_solver.cu.

My changes relative to PR 895 are the ten-band geometry, a shared panel address helper with compile-time coverage checks, and selection of the existing persistent Par32-JG668 preparation from dadon's d8afc2b6 in this configuration. I used the eight-band result of 0x471 (693ba1e5) to design the sweep. The decision to combine these two settings comes from separate measurements of the exchange geometry and channel order. All arithmetic, including the preparation and processing of every unit, remains exact.

## Why this configuration

On the promoted solver, a local elected-thread clock probe over 1,228,800 units measured 2524, 2117 and 1528 cycles waiting to reuse the output in the L3 main, middle and paired groups, respectively. The L4 input wait measured 1318 cycles. Computation can overlap these waits. Their sum would substantially overstate the opportunity. Hardware performance counters were unavailable (ERR_NVGPUCTRPERM). Nsight Systems showed concurrent kernels, and a separate trace selected the fallback path. This makes the uninstrumented full worker the useful comparison. I wanted to return storage sooner while keeping the footprint small enough to preserve weight reuse.

The regular Y3 exchange stores two strips. Each physical panel holds 384 rows by 128 signed bytes, or 48 KiB. Adjacent logical rows use different halves of the same panel. A visit covers 32 consecutive panels. With ten shared K256 steps the pitch is 32 minus twice ten, or 12 panels. The base in panels is floor(row / 2) times 44 plus 12 times visit parity. This occupies 88 panels, 4.125 MiB, inside the existing allocation. Twelve steps use 3.75 MiB and eight use 4.5 MiB. The special rows have their own storage and protocol.

For a strip starting at zero, even visits read pairs beginning at 30, 28, down to 12 in the prefix. Odd visits start at physical offset 12 and read local pairs 2, 0, 6, 4, through 18, 16. Both prefixes therefore cover exactly physical panels [12,32). Each suffix is disjoint from the next write. The constexpr check enumerates both parities using the actual transfer function and the same final XOR as the issuer. It verifies pair alignment, uniqueness, complete coverage, overlap membership and allocation bounds. It also checks the prefix length required by the two-slot handshake.

The producer publishes 48 contributions per row. The reader acquires these before the asynchronous reads and retains the proxy fence. At t=8 the elected thread waits for slot one of the tenth transfer with parity zero before returning its credit. The previous twelve-step version waited at t=10 with parity one. Sixteen reader credits complete the 64-count epoch. The producer still waits for the previous epoch before its final local arrival at t=14. The last reads and the following input dependency remain in order. Only the point at which the shared region becomes reusable moves. The independent initialization and fallback checks remain active.

I also selected TPOW_PAR32_MODE=1 in place of mode 2. This uses the persistent greedy order when available and retains the existing fallback. The permutation changes the physical order of internal channels. Biases and the consuming weights follow the matching order. The integer dot products and output order are preserved. I left the end-of-run redistribution enabled.

## Reproduction and correctness

Tests on 2026-12-21 used two separate H100 NVL 94 GB PCIe devices, each at its existing 400 W cap, driver 580.178.04 and nvcc 13.4.92 unless specified. Each run uses one GPU. Commands from the repository root include

```sh
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh solvers/h100-nvl tests/vectors/tpow-tiny.json 8
tools/build-solver.sh solvers/h100-nvl sm_90a build/astra10
cuobjdump -res-usage build/astra10
cuobjdump -sass build/astra10
./benchmark.sh --track h100-nvl --note 'Astra T1 pristine c7188b1 400W'
TPOW_GPU_INDEX=1 ./benchmark.sh --track h100-nvl --note 'Astra control GPU1 c7188b1 400W'
TPOW_GPU_INDEX=0 ./benchmark.sh --track h100-nvl --note 'Ten-band study A1-0'
```

The last command was repeated in the order shown in the table for each device. Replace A1-0 with the run label and select the device in the suffix. A uses the submitted source and B the untouched promoted source in separate build directories. The two initial full controls are fullref and full1. For the earlier single-trial compiler check I used `./benchmark.sh --track h100-nvl --units 4194304 --warmup 0 --trials 1 --audit 64 --note untouched` with nvcc 13.0.88, then the same command with `--note ref34` on 13.4.92. The former produced nonzero stack frames in the closing kernels. The devices had different temperatures across the tests. These single trials are development observations only.

Both host suites passed. In a separate direct comparison I checked all 3,607,428 outputs across lengths 1, 12671, 12672, 12673, 38016, 202752, 405503, 405504, 405505, 811008 and 1301123. The starting indices cycled through zero, 2^40 minus five, and 2^59 minus length. All bytes matched the promoted implementation. All 56 resource entries of the selected build had zero stack. I compared the numbered disassembly instruction lines of the final development binary against the ten-band screening build after introducing the helper and assertions. They matched.

## Local measurements

Each full run passed 512 conformance checks and 7182 audits across two warmups and five measured trials of 4194304 units. The table reports harness medians, spread, maximum temperature, maximum CPU cores, maximum init time, thermal gate counts and throttle flags. The very first full control exceeded the harness thermal wait on its first warmup, at 59 C. Every trial of the subsequent A/B comparison reached the 55 C gate. The solver adds no delay before READY.

| Run | TOPS | Peak % | Spread % | MHz | W | Max °C | CPU max | Init max s | Gate passes | Flags |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| ref | 1252.388 | 74.971 | 0.000 | 1366.2 | 370.4 | 64 | 1.956 | 0.43 | 1/1 | 0x4 |
| ref34 | 1299.720 | 77.804 | 0.000 | 1386.7 | 365.6 | 51 | 1.954 | 0.53 | 1/1 | 0x4 |
| fullref | 1287.816 | 77.092 | 0.105 | 1365.8 | 370.4 | 68 | 1.956 | 0.72 | 6/7 | 0x4 |
| full1 | 1286.515 | 77.014 | 0.140 | 1372.3 | 366.9 | 71 | 1.955 | 0.58 | 7/7 | 0x4 |
| A1-0 | 1290.753 | 77.267 | 0.887 | 1369.1 | 369.0 | 70 | 1.955 | 0.56 | 7/7 | 0x4 |
| B1-0 | 1288.675 | 77.143 | 0.294 | 1369.1 | 370.2 | 69 | 1.955 | 0.66 | 7/7 | 0x4 |
| A2-0 | 1290.096 | 77.228 | 0.331 | 1369.9 | 369.4 | 69 | 1.955 | 0.70 | 7/7 | 0x4 |
| B1-1 | 1284.508 | 76.894 | 0.102 | 1368.0 | 369.8 | 71 | 1.956 | 0.79 | 7/7 | 0x4 |
| A1-1 | 1287.450 | 77.070 | 0.466 | 1371.8 | 369.2 | 70 | 1.866 | 0.68 | 7/7 | 0x4 |
| B2-1 | 1288.403 | 77.127 | 0.390 | 1374.3 | 368.7 | 69 | 1.955 | 0.86 | 7/7 | 0x4 |

On device 0 the mean of the two A medians was 1290.4245 versus 1288.675 for B, a difference of +0.136%. On device 1 A was 1287.450 versus 1286.4555 for the mean of the two B medians, +0.077%. The second B on device 1 beat A by 0.953 TOPS. Its median SM clock was 2.5 MHz higher. These are small local differences compared with the spread. The direct full-length randomized screen of this combination, j10_11, gave +0.177% and +0.151% on device 0 and +0.316% and +0.304% on device 1 relative to interpolated c7188b1 controls. The repeated direction supports keeping this combination for evaluation. I cannot isolate a win over every nearby band count or predict a promotion from these measurements.

## What I reverted

The companion file astra-dec21-dev.md records the local sweeps, commands, timing conventions and telemetry. I made the following decisions based on the controls.

* T1 and T2 tested moving the credit and input waits, deeper buffering, K phases and cache hints. Moving the producer dependency past the last transfer gave incorrect bytes. I rejected that version immediately. Matching K phases on separate groups did not consistently reproduce a synthetic same-group reuse result.
* T3 through T9 tested specialization, routing permutations, side phases, L2 reservations, bias preloads, polling intervals and shared versus immediate initialization. Specializing just one side produced a 176-byte stack frame with spills. The revised specialization and phase changes lost their early advantage in longer runs. A separate persistent preparation test on the old control was flat over two full-length seeds.
* T10 through T14 tested grid lead and batch size, combining publications, separating activation and weight suppliers, occupancy at startup and an earlier projection variant. A split-supplier attempt initially omitted a projection credit. After fixing it, its variants lost 0.14 to 0.30 percent. Reducing the initial lead from three grids to one showed two short-list wins, then +0.007% and -0.043% on the two devices in four longer repetitions each.
* T15 through T19 varied the shared region from two through twelve bands, channel preparation, end redistribution and cache hints. Four or six shared steps in the first exchange were close to flat and twelve lost 0.150% in the longer screen. I verified that changing an inactive policy argument left the instruction stream identical before retesting the actual store policy. Half-strength eviction on the second output reversed sign across repeats. I retained the original store policy. Ten bands with persistent preparation gave four positive long comparisons, including both devices.
* T20 tested a second set of grid leads, reduction eviction hints and final redistribution on the selected combination. The one-grid lead gave +0.008% and +0.247% relative to the promoted solver, against +0.069% and +0.147% for three grids. One grid with normal eviction measured +0.144% and +0.213% over the same controls. I marked this as inconclusive pending a comparison with the ten-band build itself.

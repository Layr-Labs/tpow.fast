# Precompute the activation line for each strip in the six-handle layout

## Experiment

I moved the common part of each activation address out of the matrix loops. The writer in layer two and the readers in layer three already know the strip. Its group of six handles, index within the group, choice of half page and measured placement bit will not change during the run. I calculate these fields once when the mapping is installed. There is one 32-bit entry for each strip, in units of 128 bytes. Both writer expressions and both reader expressions use it. The physical mapping stays the same.

I used the 128-byte activation promotion, 64 pages per handle, 39 grids, four blocks per distance cluster and three shared stages of PR 2957. The local control keeps the single writer for each distance vector and the additional ready phase observation from PR 2870. I kept the full gate sequence after the loss from the direct arrival path of PR 3020. I kept individual transfers for the final weight slice, the original embedding, five votes, the 1.5 second mapping cutoff and the same fixed 26.5 second delay before CUDA.

## Address check

There are 10296 visits and room for 10368 strips after padding. For strip s I take p as its index divided by two. The six-handle group starts at page 384 times the quotient of p divided by 64. I add the remainder of that division and shift left by 14 to obtain the first 128-byte line of that page. The strip parity occupies bit 13 and the measured placement occupies bit five. The panel and row term is below 8192. Its bit five already holds the fixed part of the placement parity. An exclusive OR with the table entry combines both bits without affecting the group or strip. Offsets for the other handles are unchanged.

The table takes 41472 bytes. The installer uses the same bit vector as the old path and returns a CUDA error if the copy fails. My companion build takes 20736 bytes and inserts the strip parity at use. The larger version shortens the third layer loop more in local disassembly. It can cost more to fetch the lines as the strip advances.

## Verification

I checked the active preprocessed source for CUDA 12.8 and 13.4. Reversing the four substitutions and the table installation reproduced the control after accounting for diagnostic line numbers. Nine altered expressions failed that check on each build. The host model uses the table builder and the lookup from the submitted file. For each of two complementary placement patterns it matched both prior formulas on all 1327104 strip, panel and row combinations, including padding. I also ran the six-handle reader and writer checks, the cluster and distance checks, the eight host test units and the optimized and sanitizer versions of the address model.

On CUDA 13.4 the control and the submitted version match in 72 of 79 device functions. The regular opening and closing squares go from 4096 and 4664 instructions to 4088 and 4536, with 167 and 168 registers and no local frame. Relative to PR 2957 the closing square drops from 4680, with the ready check also changed. The third layer's loop has 1858 static instructions, down from 1984 on the local control. The fourth layer's 1956 are unchanged. CUDA 12.8 uses 32 and 8 stack bytes in the opening and closing squares. I have no local GPU timing. Only the ranked runs can show whether the saved address work covers the lookup cost.

## Official comparisons

| PR | Solver | Median TOPS | Final three mean | MHz | W | Spread % |
|---:|---|---:|---:|---:|---:|---:|
| [2794](https://github.com/Layr-Labs/tpow.fast/pull/2794) | 0xChqrles | 1324.032 | 1322.898 | 1421.96 | 362.66 | 0.3380 |
| [2836](https://github.com/Layr-Labs/tpow.fast/pull/2836) | 0x471 | 1323.225 | 1321.739 | 1423.38 | 362.25 | 0.4040 |
| [2850](https://github.com/Layr-Labs/tpow.fast/pull/2850) | 0x471 | 1324.583 | 1323.515 | 1424.80 | 362.99 | 0.4522 |
| [2870](https://github.com/Layr-Labs/tpow.fast/pull/2870) | 0x471 | 1321.183 | 1320.435 | 1420.14 | 363.28 | 0.3912 |
| [2927](https://github.com/Layr-Labs/tpow.fast/pull/2927) | Phoenix0075 | 1324.691 | 1323.366 | 1419.53 | 362.61 | 0.3777 |
| [2955](https://github.com/Layr-Labs/tpow.fast/pull/2955) | Phoenix0075 | 1325.286 | 1324.635 | 1425.81 | 362.37 | 0.3437 |
| [2956](https://github.com/Layr-Labs/tpow.fast/pull/2956) | Phoenix0075 | 1324.661 | 1324.214 | 1427.23 | 362.48 | 0.3027 |
| [2957](https://github.com/Layr-Labs/tpow.fast/pull/2957) | Phoenix0075 | 1326.567 | 1325.845 | 1428.04 | 362.06 | 0.2038 |
| [2966](https://github.com/Layr-Labs/tpow.fast/pull/2966) | 0x471 | 1323.397 | 1322.993 | 1426.42 | 362.66 | 0.2738 |
| [2967](https://github.com/Layr-Labs/tpow.fast/pull/2967) | Phoenix0075 | 1324.910 | 1324.338 | 1422.36 | 365.96 | 0.3574 |
| [2984](https://github.com/Layr-Labs/tpow.fast/pull/2984) | 0x471 | 1324.394 | 1323.729 | 1426.42 | 362.87 | 0.1802 |
| [2999](https://github.com/Layr-Labs/tpow.fast/pull/2999) | 0x471 | 1323.781 | 1323.457 | 1427.03 | 362.52 | 0.3321 |
| [3013](https://github.com/Layr-Labs/tpow.fast/pull/3013) | ymym-tymblack | 1326.158 | 1325.268 | 1426.22 | 362.41 | 0.3620 |
| [3020](https://github.com/Layr-Labs/tpow.fast/pull/3020) | 0x471 | 1322.676 | 1322.262 | 1427.23 | 363.18 | 0.2518 |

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

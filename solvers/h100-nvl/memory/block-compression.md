# Exact block storage and direct expansion on H100 NVL

## Local Inference Lab

I checked [the b12x scale formats](https://github.com/local-inference-lab/b12x/blob/2cc7f66aaef76a9c7cbb660a1efb865cf3f26c88/docs/lossless-scale-compression.md), the [current FlashInfer block format](https://github.com/local-inference-lab/flashinfer/blob/4d616af20c564c4516a2355927221e2f7d1f3091/docs/csf-scale-blocks.md) and its [NumPy encoder](https://github.com/local-inference-lab/flashinfer/blob/4d616af20c564c4516a2355927221e2f7d1f3091/scripts/encode_csf.py). In [DeepSeek V4.1 Flash 1214](https://huggingface.co/local-inference-lab/DeepSeek-V4.1-Flash-1214-lossless-CSF) the Lab reports a 5.98× reduction for the routed experts' MXFP4 **scale arrays**. The weight nibbles stay intact. The same separation holds for the [NVFP4 variant](https://huggingface.co/local-inference-lab/GLM-5.3-Flash-NVFP4-MXFP8-CSF-QAD). TPoW's input consists of actual signed byte values. It has no separate low-entropy quantization scales. Quantizing the bytes would violate the exact dot-product requirement.

In `csf_32x2_v1`, a row uses the lowest starting value of a contiguous interval covering the largest number of its bytes. The two interval lengths are 2 and 16. The normal data use 1 and 4 bits respectively. Every exception has a position and a replacement byte. The 32-row, two-column blocks follow 128-row, four-column tile order. I counted the fixed codes, all row bases, page origins, per-page prefixes including their final entry, and two bytes per exception. The earlier slab layout uses four bytes per exception.

## Measurements on the solver data

On 2026-12-18 I extracted the eight packed hidden weight matrices of two seeds from the host translation of the actual GPU repacker. I also used the packed activations entering L1 to L4 and the final reduced projection from 115 units checked against Rust. The two seeds were the ascending bytes from 00 to 1f and `95c08eb4f67aebcd4d8534e8994bcb9a33b85f647f3b6e8edc80011639cd1af5`. Together they gave 128 MiB of weights, 28.75 MiB of activations and 230 KiB of final sums. The measurement ran on a Ryzen 7 3700X. There is no new GPU throughput, power, clock or run spread from this size test.

I decoded every encoded byte and checked it against its source. I compared the independent C++ block encoder to the upstream NumPy functions on 236 cases, including all 5 streams on matrices with 1 to 257 columns, swizzled weights restored to 4,096 columns, activation rows, upper bits of actual sums, and synthetic rows with and without outliers. All 1,180 streams were byte-identical. The original source was inspected and used only in the external test. There is no codec or external library dependency in the ranked worker.

| Data | Offset bits | Exceptions | Block bytes / raw | Slab bytes / raw |
| --- | ---: | ---: | ---: | ---: |
| Weights | 1 | 98.8060% | 213.30% | 407.75% |
| Weights | 4 | 92.8196% | 238.83% | 421.30% |
| Activations | 1 | 98.8070% | 213.30% | 407.75% |
| Activations | 4 | 92.8253% | 238.84% | 421.33% |
| Signed head sums, low 20 bits stored directly | 1 | 0.2327% | 68.10% | 67.42% |
| Synthetic two-value rows | 1 | 1.0315% | 18.12% | 17.02% |
| Synthetic sixteen-value rows | 4 | 1.0315% | 55.62% | 54.52% |

With a 4,096-byte row, the maximum exception rates that break even are about 42.2% and 23.4% respectively. Even a smaller window of 128 source values per row left 88.18% or more exceptions in the 4-bit tests. A raw fallback chose the original bytes for every hidden matrix. The 32×2 representation would require expansion before a dense INT8 WGMMA could use it.

I also tried ordinary signed bit packing with one width byte per 128 bytes and a full decode check. All 1,048,576 packed weight blocks and all 235,520 activation blocks required eight bits per byte. LZ4 and Zstandard level 1 on independent 64 KiB chunks also grew each main buffer. The zero-filled control compressed correctly. None of the 32-byte groups in the hidden matrices or sampled activations met the exact 2:4 sparsity condition across all eight quads.

Only the sums already reduced across all 16 column tiles compressed well. Splitting each into 20 literal bits and a biased upper part kept every bit, with 137 exceptions in 58,880 values. Signed packing alone used 156,868 bytes, or 66.60% before alignment. Its test covered all signed widths and both int32 extremes. The worker currently uses in-place 32-bit bulk additions and feeds the final sums directly into the digest. A separate encoding pass would already have to read that full buffer and then write an additional stream. The original head slab has just 128 bytes per row against 32,768 bytes per row of logical activation reads and writes in the separate-layer path. I did not add a codec there. [Hopper inline compression](https://docs.nvidia.com/cuda/hopper-tuning-guide/index.html#inline-compression) is a separate allocation feature. The local GTX 1070 Ti reports zero for `CU_DEVICE_ATTRIBUTE_GENERIC_COMPRESSION_SUPPORTED`. These tests do not measure hardware compression.

## Exact algorithm screens

A second line of experiments looked at a seven-product 2 × 2 decomposition. A sum of two signed bytes plus one lies in the range from −255 to 255. A sparse selector can encode its sign by selecting the other operand or its complement, while an unsigned byte holds its magnitude. A row correction and an input-independent column correction restore the integer result. This passed 33,554,432 single-wide products, 1,044,484 double-wide products using two passes and 32,768 K2048 dots.

A Boolean search over the products of one- and two-entry forms found no seven-product decomposition with at most two products widening both operands. A seven-product solution exists with three such products. This is a necessary test modulo two for the tested integer formulas. An independent search over small changes of basis in Strassen's algorithm found the same counts. For this encoding, four single passes and three double passes exceed eight ordinary products. I rejected the change. These searches do not rule out other exact algorithms.

I also minimized a weighted bit-change proxy over signs for four adjacent weights. MaxSAT matched the direct dynamic program on all 1,052 sampled groups. A per-weight sign choice using sparse selectors cut the proxy by about 29.16% across the four matrices of the public seed. This moves the weights to the sparse A operand and requires the other operand and its complement. The measured sensitivity in the existing dense orientation was to B. The [earlier sparse probe](ptx-cache.md) shows why the switching proxy alone cannot justify the operand expansion. Giving each dense output one sign for the entire reduction, with a row-sum correction and complement-aware ordering, saved only 0.116% to 0.127% of the proxy. No claimed change in GPU power follows from these numbers.

## Reproduction

The external check bundle uses `bash run.sh` from the TPoW checkout with the solver source and Rust library. The size checks use g++ with `-std=c++17 -O3 -march=native`, LZ4, Python 3, Zstandard and NumPy outside the sandbox. The format comparison pins the encoder above by content hash. I ran the equivalent stages individually, including `bash ratios.sh` and `bash cross.sh`. The comparison measures bytes, without timing the solver. All volume ratios include literal payload bytes.

The promising implementation detail from b12x is direct expansion into the consumer's native layout. For TPoW the entire first embedding is reproducible from 64 raw bytes per row and the shared model. The compact path already uses this property. A separate experiment assigns those raw bytes to a cluster, generates each 256-column group once and keeps the expanded panels in shared memory. The reduction still consumes every original INT8 value.

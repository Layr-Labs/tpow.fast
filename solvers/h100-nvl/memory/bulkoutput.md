# Bulk output stores for the four-row product

## Hypothesis before editing, 2026-12-18

In [issueorder.md](issueorder.md), one
comparison at 310 W ran the ordinary
product at 1050 MHz versus 1140 with
projection. The projection uses a separate
product and has much less global output,
so the entire gap cannot be attributed
to the output instructions. Check whether
staging the ordinary output in the last
activation slot lets the issuing warp
aggregate its stores more efficiently.
The older m2 in [campaign.md](campaign.md)
placed a transposed result in retired
weight regions. This version should keep
both weight regions intact across the turn
and both storage layouts unchanged.

One shared activation slot holds 48 KiB.
Each group owns two independent 8 KiB
regions for two slices of 128 columns and
64 rows. Quantize and deposit the packed
bytes in the final physical slot after
the last wait, using only instructions
within the same warpgroup to rendezvous.
Publish that slot's remote credits after
the issuing warp has observed the async
source read completion. The next tile's
even slot remains available during the
epilogue. Complete all writes before exit.
Aim for 0.4% on the ordinary layer. Any
spills, assignment conflicts or lost
overlap may erase the saving.

### Coverage and store sizes

`g++ -std=c++17 -Wall -Wextra -O3 -Itg12 bulk41.cpp -o bulk41 && ./bulk41`

The two 24 KiB activation slabs are separated by a
32 KiB weight region. Each activation slab has an
8 KiB subsection for each of the three groups.
The original 16-byte vector stores now target
SW64 addresses in these subsections. A fence to
the async proxy followed by a group barrier
precedes the bulk store. The issuing thread waits
for the reads from shared storage. All such
threads are in the first warp of the group,
synchronized before the peer arrivals. There
is also a complete wait before exiting the grid.

Keep the regular stores on the 12 side blocks.
Twelve tile turns there keep the previous activation
in the odd slot. On the other 15,360 tile visits
there is always a new activation. For both
halves of a 384-row strip, 18,432 vector checks
with 4, 8 and 24 KiB transfers confirmed the
output locations without overwriting the weight
slabs. The credit dependency test for 2 by 4 and
4 by 4 shapes checked the two senders for even
credits and both warpgroup and block-wide
rendezvous on stage 15. All eight graphs were
acyclic, with a total of 55,296 events,
187,592 dependencies and 29,184 peer checks.

| Build | Store strategy |
|---|---|
| bk0 | Two 8 KiB transfers from lane zero |
| bk1 | Use separate lanes in the first warp |
| bk2 | Four 4 KiB transfers as each section becomes ready |
| bk3 | CTA barrier and two 24 KiB copies |
| bk4, bk5 | Just the low or high 8 KiB by bulk copy |
| bk6 | High before low instead of low before high |
| bk7, bk8, bk9, bk10 | Start the first transfer as soon as possible in bk0, bk1, bk3, bk4 |
| bk11, bk12 | Commit each transfer separately as it is issued in bk2, bk7 |
| bk13, bk14 | Request evict-first or evict-last for bk0 |
| bk15 | Only enable bk0 in 4 by 4 groups |
| bk16, bk17 | Alternate even credit warp as in bi2 with bk0, bk7 |

### Development comparison

With both CUDA 13.4.92 and 12.8.93, all builds
have zero spill stores and loads and no C751
warnings. Disassembly of 13.4.92 on sm_90a
shows 32 IGMMA and six WARPGROUP.DEPBAR in
each ordinary main entry point. The first
bulk version has eight STS.128, two UBLKCP.G.S,
one UTMACMDFLUSH and no STG sites. The control
has eight STG sites. The partial implementations
have four STG and four STS.128. The new
ordinary main product needs 158 to 165 registers.

The GPU, control and layout probe are recorded
in [rawinput.md](rawinput.md). Compare the
19 alternatives to sx0 on the selected 4012356
order using CUDA 13.4.92. All initial hashes
were `48abb79b857e80d2`. Each implementation
also matched all 830,472,192 output bytes of
the control on seven new data sets. Memcheck
on a separate set reported zero errors and
a byte-for-byte match. The commands use rd9
as in [issueorder.md](issueorder.md). The
paired statistic is the relative difference
in the sum of rates from two rounds, reversing
order in each second round. The standard error
is in percentage points over pairs. No trial
CPU accounting in these external kernel tests.

```sh
VERIFY=1 RAND=412006 timeout -k2 32 /workspace/scope/rd9 1 7 0 sx0_4012356_8_0 bi2_4012356_8_0 bk0_4012356_8_0 bk1_4012356_8_0 bk2_4012356_8_0 bk3_4012356_8_0 bk4_4012356_8_0 bk5_4012356_8_0 bk6_4012356_8_0 bk7_4012356_8_0 bk8_4012356_8_0 bk9_4012356_8_0 bk10_4012356_8_0 bk11_4012356_8_0 bk12_4012356_8_0 bk13_4012356_8_0 bk14_4012356_8_0 bk15_4012356_8_0 bk16_4012356_8_0 bk17_4012356_8_0
VERIFY=1 RAND=412613 timeout -k2 32 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd9 1 1 0 sx0_4012356_8_0 bi2_4012356_8_0 bk0_4012356_8_0 bk1_4012356_8_0 bk2_4012356_8_0 bk3_4012356_8_0 bk4_4012356_8_0 bk5_4012356_8_0 bk6_4012356_8_0 bk7_4012356_8_0 bk8_4012356_8_0 bk9_4012356_8_0 bk10_4012356_8_0 bk11_4012356_8_0 bk12_4012356_8_0 bk13_4012356_8_0 bk14_4012356_8_0 bk15_4012356_8_0 bk16_4012356_8_0 bk17_4012356_8_0
```

`RAND=412161 timeout -k3 69 /workspace/scope/rd9 23 14 0 sx0_4012356_8_0 bi2_4012356_8_0 bk0_4012356_8_0 bk1_4012356_8_0 bk2_4012356_8_0 bk3_4012356_8_0 bk4_4012356_8_0 bk5_4012356_8_0 bk6_4012356_8_0 bk7_4012356_8_0 bk8_4012356_8_0 bk9_4012356_8_0 bk10_4012356_8_0 bk11_4012356_8_0 bk12_4012356_8_0 bk13_4012356_8_0 bk14_4012356_8_0 bk15_4012356_8_0 bk16_4012356_8_0 bk17_4012356_8_0`

247 samples, 1035.0 MHz, 307.98 W, 54 °C, mask 0x4.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| sx0_4012356_8_0 | 1050.21 | 62.87 | 3.06 | +0.000 | 0.000 |
| bk13_4012356_8_0 | 1047.54 | 62.71 | 3.15 | -0.269 | 0.240 |
| bi2_4012356_8_0 | 1040.23 | 62.27 | 2.71 | -0.348 | 0.313 |
| bk8_4012356_8_0 | 1033.64 | 61.88 | 2.45 | -1.583 | 0.314 |
| bk10_4012356_8_0 | 1027.19 | 61.49 | 2.13 | -1.923 | 0.304 |
| bk17_4012356_8_0 | 1024.87 | 61.35 | 2.97 | -2.052 | 0.328 |
| bk5_4012356_8_0 | 1025.91 | 61.41 | 4.52 | -2.108 | 0.328 |
| bk12_4012356_8_0 | 1023.36 | 61.26 | 3.12 | -2.214 | 0.352 |
| bk7_4012356_8_0 | 1023.62 | 61.28 | 1.27 | -2.232 | 0.354 |
| bk4_4012356_8_0 | 1027.52 | 61.51 | 4.67 | -2.233 | 0.179 |
| bk3_4012356_8_0 | 1028.72 | 61.58 | 3.68 | -2.244 | 0.138 |
| bk16_4012356_8_0 | 1024.13 | 61.31 | 2.64 | -2.289 | 0.286 |
| bk11_4012356_8_0 | 1024.71 | 61.34 | 4.97 | -2.292 | 0.461 |
| bk14_4012356_8_0 | 1027.03 | 61.48 | 1.13 | -2.306 | 0.366 |
| bk0_4012356_8_0 | 1022.73 | 61.22 | 5.75 | -2.366 | 0.283 |
| bk1_4012356_8_0 | 1025.04 | 61.36 | 1.91 | -2.372 | 0.242 |
| bk9_4012356_8_0 | 1027.81 | 61.53 | 2.48 | -2.423 | 0.202 |
| bk6_4012356_8_0 | 1021.09 | 61.12 | 5.69 | -2.511 | 0.610 |
| bk2_4012356_8_0 | 1018.87 | 60.99 | 1.82 | -2.565 | 0.304 |
| bk15_4012356_8_0 | 1024.24 | 61.31 | 3.34 | -3.135 | 0.516 |

### Retest the best bulk copy against direct stores

`RAND=413367 timeout -k3 43 /workspace/scope/rd9 41 30 0 sx0_4012356_8_0 bi2_4012356_8_0 bk13_4012356_8_0`

132 samples, 1035.0 MHz, 308.22 W, 52 °C, mask 0x5.

| Test | TOPS | Peak % | Spread % | Change % | SE |
|---|---:|---:|---:|---:|---:|
| bi2_4012356_8_0 | 1045.52 | 62.59 | 10.00 | +0.241 | 0.257 |
| sx0_4012356_8_0 | 1041.08 | 62.32 | 8.57 | +0.000 | 0.000 |
| bk13_4012356_8_0 | 1039.91 | 62.25 | 8.64 | -0.266 | 0.396 |

### Verdict

Revert. The L2 evict-first hint in bk13
improves upon ordinary bulk stores but still
lost to the direct stores by 0.269%, SE 0.240,
then 0.266%, SE 0.396. It won only three of
the fifteen pairs in the second comparison.
The unhinted bk0 lost 2.366%, SE 0.283. The
extra staging and delayed release are costs
of this approach even when all weights are
retained.


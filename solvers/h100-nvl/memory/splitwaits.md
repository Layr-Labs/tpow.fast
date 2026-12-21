# Split the two online L1 checks across consecutive matrix stages

December 21, 2026 UTC. This H100 NVL experiment isolates one timing change on i-habib's parallel input version 24443192. On the full online opening, the elected thread of each L1 block checks permission to overwrite its old output at stage 12. It still checks readiness of the next input at stage 13. The previous implementation checked the next input and then the old output, both after the same stage 13 matrix commit.

## Control and motivation

I used the promoted c84fa822 source at cc8c1ee with the parallel input header from 24443192. The latter measured 1295.572 TOPS over 6.993031 seconds at 1404.53 MHz with 7182 successful audits. It was the fastest complete public median when I chose this test. The underlying promoted solver by 0x471 measured 1292.875 TOPS over 7.007620 seconds. A difference of a few TOPS may be noise.

My 666651f4 measured 1292.933 TOPS with the same parallel input waits and wider bias reads. My 537a336a with the polls moved to the producer measured 1260.358 TOPS. Both passed all 7182 audits. I dropped the wider loads and retained the version with the polls on the writers. This leaves the producer free to fill private slots while both writers check the returns from the old readers. The header is identical to 24443192. As in 0x471's a615a5d5, the two leaders gate all writes into a reused region on the return of its two previous strips. The single barrier on those checks and the retry sleep stay intact.

The remaining serial work is on L1 itself. A late input at stage 13 delays the first request for the output counter even if that output has already been released. Each successful request is a separate ordered global load. The two tests protect different allocations and refer to different visits. I want the first test to run while the preceding batch of matrix operations is outstanding. The critical risk is that L2 has one fewer stage to finish its old reads. If that becomes the limiting event, issuing the poll earlier can slow the pipeline.

## Scope of the change

Only the live 4 by 4 first-layer path moves the check. The code uses the same elected thread, the same strip field of cta_meta and the same acquire helper as before. When visit i is at least two, it checks the address at four times (i minus two) plus the strip in cons_done. All 16 contributions are still necessary. This condition also applies to the final visit, which has a previous output slot to protect even though there is no next input to fetch. The first two visits have fresh slots. The next-input check is still conditional on another visit and still observes the two producer contributions and the asynchronous proxy fence.

The L2 readers, the prefilled opening, the supplemental path, the two closing layers, the memory layout and the host policy stay as in the control. The input return still happens after the final transfer arrives. No load is satisfied speculatively. The difference from d4e85c8f's two-lane parallel acquire is intentional. One elected thread keeps both responsibilities here. Consecutive matrix batches provide separate opportunities for the waits to overlap other work.

## Ordering and progress

For visit i, the layer-one groups publish visit i minus one after their first matrix commit, early enough for the layer-two readers finishing i minus two. The readers can issue their final read and return the old output without waiting for this visit's output. The next input producer may need the return from i minus one to overwrite its old input page. That return was issued by the previous visit. The two buffer rings therefore still allow forward progress.

The stage 12 check precedes the issuer's stage 14 and 15 transfers. Every writing group waits for the last transfer before it can finish the tile. The issuer's check therefore covers the other two groups as well. This detail matters. Moving the poll to the issuer after the final transfer would leave independent store paths without that ordering. The final transfer is the synchronization point that must stay downstream of both checks.

I checked a host graph that includes both input strip returns, early group publication, next-input readiness, final transfers, separate stores by all three groups and the layer-two returns. Equivalent issuers within a strip are represented by their joint completion. For one through eight grids, four strips per visit and 264 visits per grid, the model covered 37952 reused strips. Both the control and this version sorted without cycles. Each store path depended on the old return in every reuse case. A negative control after final issue left the two nonissuing groups unordered in all 37952 cases each. This is an ordering check in a model. Device validation remains essential.

## Local compilation and checks

```sh
src=solvers/h100-nvl
python3 tools/check-repo.py
tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=auto tools/build-solver.sh "$src" sm_90a "$out/solver"
cuobjdump -res-usage "$out/solver"
cuobjdump -sass "$out/solver"
```

Both host suites passed eight cases each. I built the control and the change on CPU-only Linux with CUDA 12.8.93 and CUTLASS 3.9.2. Local toolkit declarations were adjusted for four host math functions on glibc 2.41 and linking used stubs. The local build used the unsandboxed fallback. No tooling or binary is included. The full local run could not query an NVIDIA GPU because nvidia-smi is absent.

I extracted the sm_90a code and compared the ELF text sections of the 54 functions against the parallel writer control. All but hidden_pipe_l12<4, 4, true> were byte-identical. The affected body remained 29184 bytes at 160 registers per thread, 32 static integer matrix instructions and zero stack and local allocation. It retained its 32 shared bias pair reads. Across the image the text total stayed 1156608 bytes and no function changed its register count. Relative to the promoted source alone, the parallel input header also changes the input kernel.

Verdict pending hardware measurement. Local tests supplied no timing, percentage of peak, driver, spread, clocks, temperature, power, throttle reasons or maximum CPU use. I will compare the complete median and audit counts with the earlier parallel writer result, taking clock differences and trial variation into account.

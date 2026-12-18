# Issuing the first activation transfer

## Diagnostic plan, 2026-12-18

This follows the out-of-range address in
[six.md](six.md). With dynamic input phases, ua1 worked
for every tested input. The otherwise identical ua5
with fixed phases failed on the first activation
multicast at instruction offset 0x16860. At that site
a single elected lane polls a counter, then issues
the transfer. The binary contains a YIELD in the poll.
Examine how both halves of the branch use the warp's
uniform registers before the next WARPSYNC. In
particular at offset 0x166f0 ua5 uses UR5 as the
column rank, which must stay between zero and three.
The other lanes use UR5 to form a multicast mask at
0x16a80. Check the actual tg12 binaries as well as
ua1 and ua5. Avoid inferring a cause from a single
program counter. Re-run the failing example with
the poll split from the transfer by a warp rendezvous.
Also try having the whole warp poll, bearing in mind
the extra load pressure. Exclude versions with spills.
The aim is correctness of both specializations.
Reducing retries by removing the divergent polling
path could also save 0.1% of the first layer.

### Static comparison

```sh
cuobjdump -sass "$f" > "$f.sass"
python3 ../poll19.py ua*.sass ub*.sass uf*.sass
python3 ../poll19.py tg12.sha.sass tg12v.sha.sass entryoff.sha.sass
```

Look at the nearest forward predicate branch around
YIELD with a target less than 4 KiB beyond it. List
uniform registers defined before the yield on the
first path and read before redefinition afterwards.
Intersect this set with uniform registers written on
the second path before its next synchronization or
branch. Inspect matches in the assembly. This is a
limited diagnostic and does not model all control flow.

Of the 22 ua and ub builds only ua5 showed a match.
The branch at 0x16520 skips ahead to 0x16a20. On the
first path the rank is extracted at 0x16580. There is
a YIELD at 0x165e0. Of UR5, UR14 and UR15 that are
used again before the end of this path, only UR5
is also written on the other path before 0x16b10.
The activation multicast reported by the checker
uses an offset derived from this register. A mask
in place of a rank in the range [0,3] would make
the offset much too large. Neither the 13.4.92
nor the 12.8.93 tg12 worker showed this overlap.
The normalized list of all 5,920 instructions of
feed_first matched between ua0 and the 13.4.92
tg12 worker. The 13.4.92 entryoff build of b273646b
also had no matches in this limited scan.

The first five uf tests use the failing fixed phases,
the next five the unchanged mainline schedule.
In uf0 and uf5 let the elected lane poll then reconverge
the warp. In uf1 and uf6 use all lanes with a warp
barrier. In uf2 and uf7 use lane zero with a warp
barrier. In uf3 and uf8 have all lanes poll. In uf4
and uf9 use a warp vote on the elected lane's
acquisition and then a barrier. All the polls are
in a separate branch before the first transfer.
All ten compiled without the identified overlap,
without stack spills and without C751. They used
166 registers in feed_first and 158 in feed_side.

### Hardware and fresh control

H100 NVL at the provider default of 310 W, AMD EPYC
9454, driver 595.112.13, CUDA 13.4.92, sm_90a and
CUTLASS 3.9.2, 2026-12-18. These and the other tests in
handoff.md, credits.md and weightgroups.md ran on the same board. Before
timing individual products, use fdb2f20 with only the
initial wait disabled. This CPU lacks AMX.

`REPS=1 UNITS=4194304 WARM=0 GATE=55 timeout -k2 74 python3 -u /workspace/mirror.py orig`

| Test | Worker | Runs | TOPS | Peak % | Spread % | MHz | W | Max °C | Mask | Cores | Diff % | Pair SE |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| q19ctl | orig | 2 | 999.192 | 59.81 | 0.90 | 975.0 | 308.88 | 55 | 0x4 | 0.0055 | +0.000 | 0.000 |

## Device checks

```sh
timeout -k3 62 /workspace/scope/weights8 10 6 3862 1 48 > data
VERIFY=1 RAND=32378 timeout -k2 36 /workspace/scope/rd11 1 12 0 ua0_0124563_8_0 uf0_0124563_8_0 uf1_0124563_8_0 uf2_0124563_8_0 uf3_0124563_8_0 uf4_0124563_8_0 uf5_0124563_8_0 uf6_0124563_8_0 uf7_0124563_8_0 uf8_0124563_8_0 uf9_0124563_8_0
VERIFY=1 RAND=32378 timeout -k2 45 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 1 0 ua0_0124563_8_0 uf0_0124563_8_0 uf1_0124563_8_0 uf2_0124563_8_0 uf3_0124563_8_0 uf4_0124563_8_0 uf5_0124563_8_0 uf6_0124563_8_0 uf7_0124563_8_0 uf8_0124563_8_0 uf9_0124563_8_0
VERIFY=1 RAND=32378 timeout -k2 85 compute-sanitizer --tool memcheck --show-backtrace no --print-limit 3 --error-exitcode 55 /workspace/scope/rd11 1 1 0 ua0_0124563_8_0 ua0_0123456_8_0 ua0_4560123_8_0 ua0_4506123_8_0 ua0_4056123_8_0 ua0_0456123_8_0 ua0_4501623_8_0 ua0_4051623_8_0 ua0_0451623_8_0 ua0_4015623_8_0 ua0_0415623_8_0 ua0_0145623_8_0 ua0_4501263_8_0 ua0_4051263_8_0 ua0_0451263_8_0 ua0_4015263_8_0 ua0_0415263_8_0 ua0_0145263_8_0 ua0_4012563_8_0 ua0_0412563_8_0 ua0_0142563_8_0 ua0_0124563_8_0 ua0_4501236_8_0 ua0_4051236_8_0 ua0_0451236_8_0 ua0_4015236_8_0 ua0_0415236_8_0 ua0_0145236_8_0 ua0_4012536_8_0 ua0_0412536_8_0 ua0_0142536_8_0 ua0_0124536_8_0 ua0_4012356_8_0 ua0_0412356_8_0 ua0_0142356_8_0 ua0_0124356_8_0
```

The scan chose 0124563. All ten modified protocols reproduced
the initial checksum `b80ccac297398bdf` and matched all
830,472,192 output bytes on each of 12 fresh inputs.
The checker ran each variant plus the control on the
initial and one additional input and reported zero
errors. In a separate run of the checker, all 35
possible layout assignments of ua0 also matched
the initial checksum and the entire additional
output. This completed with zero errors, resolving
the incomplete check in six.md.

This supports a problem with the generated instruction
sequence in ua5. There was no direct measurement of
the contents of UR5 at the fault. The change to warp
polling was sufficient to get all the variants through
this test. The six-producer schedule still loses in
[six.md](six.md). For timing on the original schedule
see [credits.md](credits.md).


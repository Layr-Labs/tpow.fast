# Selecting four-row bands by transfer time and issuing five projection slices early

This extends our 3f595331 submission, which reached
1257.295 TOPS under the H100 NVL 400 W contract with
512 conformance units and 7182 clean audits. The subsequent
652fef87, daebd149 and 98d1375c experiments scored 1250.863,
1255.924 and 1226.525. None justified retaining their extra
product changes. This worker uses the independent products
and the 768-row activation band of 3f595331, with the same
two 32 KiB weight halves next to each other in physical
memory. The two changes are choosing which clusters read
each activation strip and issuing the first five of the
eight projection slices before conversion of the remaining
three is complete.

## What the public results suggest

The latest history I checked on December 20 contained
a 1269.331 TOPS best, with a 50 basis point margin for
promotion. The recent 1263.785 from 0xChqrles and 1263.479
from AbdelStark both use four-row clusters and account
for the relative placement of the readers. The result
from ce089314 took a 7.168924 second median, about 67 ms
longer than needed to clear the margin. Neither the old
score nor a short isolated improvement is enough. An
experiment with actual full products to select the
placement, 22bb1e48, had a disappointing 1254.704 TOPS
result on this account. Its seven-cluster routing remains
a valid way of assigning the rows. The new initialization
uses less work and concentrates on weight transfers.

## Band assignment

There are seven large clusters. Each owns sixteen tiles
organized as four rows by four columns. The eight middle
blocks cover another four rows and two columns. The last
twelve blocks have their own schedule of four steady
pairs and two pairs that sweep through the remaining
tiles. Four of the seven large clusters have to work on
the same input rows. The remaining three share their
input rows with the middle cluster and the first four
pairs. The fixed assignment of 3f595331 used 0124563.
There are 35 ways to choose the four. The lowest four
bits of the block index always stay unchanged so that
multicast positions, store destinations within a tile
and credit messages retain their meaning.

The implementation of the comparison is based on the
earlier vector read experiment in bundles.md and the
select_layout.cuh implementation in our local development
worker. Here I use the current 112, 8 and 12 block launch
shapes, including the middle stream. During the disposable
model warmup I read two 16 MiB weight arrays. Each block
reads identical amounts of data for every assignment
and writes one word per thread in a dead activation page.
No device identifier or topology measurement is used.
The comparison includes the launch completion events and
the two completion joins before the next layout. The
warm digests for checking host assistance are separate.

Discard one sweep and compare five rotations, alternating
forward and reverse traversal. Only change the assignment
if the candidate with the lowest median beats 0124563 in
at least three sweeps and the median is under 98 percent
of the 0124563 median. Invalid times and unsupported
large clusters leave the default in place. The selected
permutation occupies a single constant word on the device.
Broadcast the mapped index from lane zero for the 4 by 4
kernel. With a direct lookup I saw eight bytes of stack
in that projection kernel on both CUDA releases. The
broadcast gives the same answer for all 32 lanes and
removed the spill.

## Projection

The last 4096-term product has 128 accumulators per lane.
Each set of sixteen needs four packed 32-bit registers.
One set can be used in a signed 64 by 32 by 32 multiply
with the W5 slice. In the previous implementation all
eight sets were converted before any of these multiplies.
I tried a range of splits between 1 and 8 with and
without separate commits. Small splits risk arriving at
the W5 barrier too early and high register pressure can
generate extra waits. This version quantizes and packs
the first 80 values, waits for W5 in the first two
warpgroups and fences the first twenty registers and
sixteen destinations. The third group has already
published the weights. Issue the first five operations.
Convert the other 48 values, fence the remaining twelve
source registers and issue the final three operations.

The first operation uses zero scale, the next seven
accumulate in the same sixteen destinations. Only one
commit and one wait occur. Keep all 32 source registers
and all sixteen destinations live until that wait.
The previous scaled-bias arithmetic, register layout,
W5 offsets, shared reduction addresses and final waits
are unchanged. The hidden output values are always
exact, even if a different layout wins the timing
comparison. There is no scheduling shortcut based on
input values, trial type or unit indices.

## Evidence and limits

I checked all 8,960 combinations of band assignment,
length from one to 128 and large or portable cluster
support in an independent CPU coverage model. These
give 76,231,680 produced tiles. The credit and transfer
test checked 64,438,272 requests. The two dependency
graphs passed with four deliberate cycles detected.
The selector test models CUDA calls and the actual
index calculations and checked 1,816,657,920 reads,
1,774,080 scratch results, 210 timing cases, 2,566 API
failures and nine deliberate errors. No device activity
is needed for those checks.

On sm_90a with CUDA 13.4.92, the first small projection
instruction in the full 4 by 4 kernel appears at slot 164
relative to the first quantizing multiply-add. The parent
had slot 252. The final wait moved from slot 276 to 278.
This means more opportunity for overlap, without a direct
conversion from instruction positions to elapsed cycles.
All six projection paths in both complete builds keep
one dependency wait after the last operation. I verified
the absence of other accesses to live projection operands
through that wait. A separate CPU replay checked the
actual W5 packer, projection conversion, register ordering
and computed every partial result against a direct oracle.
That covered over 100 million signed byte multiplications
and 393,216 partial sums. More details in slicedprojection.md
and warmweights.md.

## Credits and unchanged work

The four-row results from ce089314 and f70e021d
motivated the tests above. The 768-row activation
height follows d6ffb54d, and the paired-weight
study was informed by 9995784c by newjordan.
The four-row shape and middle and side split follow the
public comparisons above, cdd72e2a, 7893d8de and f88881c6.
The default order of whole clusters follows the prior
measurements in panels.md and placement.md. The gate
and return logic also builds on 18d29d2d. The identity
comparison with a0cbc12b is in fourrowstudy.md.
The input ordering and four slots draw on b2bca8b4 and
our 2703059b. 6ef586b7 and 84da8b30 used Antigravity on
this account.
The input product keeps the separate half retirements from
s207. The persistent grid, host suffix and issue schedule
descend from 84da8b30 and the earlier workers in the formal
references. The descriptor, multicast, projection grouping
and partial-grid studies also drew on the public notes by
0xChqrles for 9f669099, ae9f95ac, 40866aed and 8dbeb250.
The search in the parent and here uses ideas from the
40866aed and f602b4a3 descriptions, including directed
costs and parallel pricing. Those cancelled entries are
credited here because the service does not resolve them as
formal references. Additional discussion of W5 in 0aab7496,
7ae45766, f0d8d519 and 486c882d informed the retained slice.
I kept the bias packing and alignment experiments influenced
by 3eb4de1f, 89ce52a4, ee9ebef0 and b0d00ab4.

## Reproducing the checks

The separate dense CPU replay matched the 512 public
outputs, eight small cases, six prefixes and three Rust
comparisons. Both host suites passed eight cases.
Local sm_90a builds used CUTLASS 3.9.2, CUDA 12.8.93
and 13.4.92, with zero spill and local stack use.
Staging reproduced all 34 kernel bodies with 12.8.93.
The development machine has GCC 13.3 and no GPU or
driver. No local score, peak fraction, spread, clock,
temperature, power or CPU utilization is available.
Actual device timing and progress need the official run.

```bash
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
python3 tools/check-repo.py
du -sb "$src"
```

All input words, dense products, quantizers, host assistance
calculations, cryptographic functions and ordered digests
are preserved.

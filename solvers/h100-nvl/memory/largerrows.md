# Larger tiles for row distances, 2026-12-19 UTC

The 64 by 64 lower triangular search in
[p907](parallelrows.md) makes 8,320 requests for pairs
of 64 rows. Modeling each block's two full input slices
gives 8,320 times 524,288 bytes or 4,362,076,160 bytes.
The 128 by 128 suggestion in f602b4a3 by 0xChqrles
takes 2,112 times 1,048,576 bytes or 2,214,592,512
bytes. These are instructions' requested bytes before
cache effects. The goal is to reduce the startup cost
of the larger search without changing any distances.

## d961 and d984

Use a two by four array of warps. Each covers 64 by
32 points. Work over contiguous chunks of either 64
or 128 bytes per row using two shared slots. Their
row pitches of 80 and 144 bytes give aligned
16-byte vectors. Use a single warp-level matrix
load for four fragments. The
[PTX matrix load](https://docs.nvidia.com/cuda/parallel-thread-execution/index.html#warp-level-matrix-instructions-ldmatrix)
returns 32 bits to each lane per 8 by 8 b16 input.

For A, providers in groups of eight cover successive
halves of 16 rows at the low and high 128-bit positions
of each 256-bit slice. For B, take both positions
for the first eight rows before both for the next
eight. The initial d928 through d935 used the same
order for A and B. These required extra movements to
present B in consecutive register pairs. The new
order keeps both operands in place for the binary
matrix operations. Exact row populations and a common
one-bit count still compute each XOR distance.

Once all reads are over a block barrier allows the
input storage to hold the clipped 128 by 128 table
at pitch 132. Write pairs to shared memory, synchronize
again and write four horizontal costs at once.
Off-diagonal blocks write the transpose as well.
Groups of eight lanes write 32 adjacent bytes along
four rows. The transposed access shares a source word
among four lanes. Diagonal blocks own all 16,384
entries in their tile and skip the second pass.

## Screen

Compared d912 to d983 on CUDA 13.4.92, sm_90a.
The 128-thread cases with 128 or 64 tensor
instructions in the inner loop use up to 254 registers.
d920, d924 and d972 have local transfers. Exclude them.
The first full build of d965 failed because its extern
shared array had the same name as a byte array in
another kernel. Rename this array to distance_storage
in d984. d961 uses a static allocation. d984 requests
73,728 bytes using the launch attribute and a dynamic
allocation. Both full builds, including CUDA 12.8.93,
have 128 registers and no stack or local transfers in
the distance function. All other 28 functions on each
build match p907 byte for byte.

| Version | Shared bytes | BMMA per loop | Slots per loop | Iterations |
|---|---:|---:|---:|---:|
| d913, scalar | 40960 | 32 | 131 | 64 |
| d929, B reordered in registers | 40960 | 32 | 147 | 64 |
| d961, B in operand order | 40960 | 32 | 98 | 64 |
| d984, longer slice | 73728 | 64 | 175 | 32 |

The slot count includes the copy for the next stage
even on the last iteration where the code skips it.
It cannot measure elapsed time.

## Tests

```sh
python3 dgen.py
python3 ldgen.py
python3 ldchg.py
python3 d985.py
for a in d961 d984
do
    python3 pcode.py "$a" p907
    bash drun.sh "$a"
    bash dmath.sh "$a"
done
```

The host replay compiles the tile constants, load indices,
shared addresses of providers and output store formulas
extracted from each candidate. It simulates the registers
received by each lane, computes the Boolean intersection
using plain integer population counts and checks that every
output byte has exactly one owner. On four matrices per
version all 67,108,864 results agreed with an independent
XOR calculation. Two controls per version either exchanged
the source halves or repeated transpose stores. Both were
caught by assertions. Including the same calculation in
the worker arithmetic replay matched the eight reference
digests, six prefixes, three extra Rust cases and all
512 dense outputs in each variant. Keep d984 for further
integration. No device timing yet.

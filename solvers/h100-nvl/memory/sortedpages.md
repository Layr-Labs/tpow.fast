# Sort activation pages so one comparison selects the strip phase

## Hypothesis

PR 1265 found a small paired
improvement on a private card
with a local Y2 and an early
store address. My PR 1267
used one 2 MiB page per 192-row
tile. That arrangement put
eleven of every twelve planes
on the selected half under the
address model.

I want to retain the traffic
saving and spend less per address.
A full strip now fits in three
pages, with one comparison for
all six planes. That permits 56
grids in a full bundle with every
strip covered. The question is
whether this offsets the additional
address instructions and the cost
of mapping more pages. The 39-grid
results and the 65-grid experiments
below leave little room for overhead.

## Prior evidence

I verified the five official rates
per entry on the H100 NVL at 400 W
with CUDA 13.4.92 and driver 595.112.07.

| Worker | TOPS | MHz | W | Spread % |
|---|---:|---:|---:|---:|
| [d5bbaeea](https://github.com/Layr-Labs/tpow.fast/actions/runs/51076507462) | 1306.368 | 1410.61 | 367.08 | 0.2132 |
| [364f8d89](https://github.com/Layr-Labs/tpow.fast/actions/runs/51099243967) | 1307.403 | 1409.59 | 366.94 | 0.3022 |
| [fdd01972](https://github.com/Layr-Labs/tpow.fast/actions/runs/51152544996) | 1306.361 | 1415.27 | 366.34 | 0.1811 |
| [0b75574b](https://github.com/Layr-Labs/tpow.fast/actions/runs/51160721231) | 1304.562 | 1404.12 | 367.71 | 0.3595 |
| [4f3f386d](https://github.com/Layr-Labs/tpow.fast/actions/runs/51163117324) | 1305.988 | 1416.69 | 366.08 | 0.1997 |
| [5f606e18](https://github.com/Layr-Labs/tpow.fast/actions/runs/51164601620) | 1306.723 | 1411.82 | 366.93 | 0.0845 |
| [53072399](https://github.com/Layr-Labs/tpow.fast/actions/runs/51166865826) | 1304.837 | 1405.34 | 367.24 | 0.2802 |
| [4723a19f](https://github.com/Layr-Labs/tpow.fast/actions/runs/51171745499) | 1304.596 | 1408.78 | 367.20 | 0.3282 |
| [ab244916](https://github.com/Layr-Labs/tpow.fast/actions/runs/51179922712) | 1304.728 | 1410.41 | 366.41 | 0.1945 |
| [643145bd](https://github.com/Layr-Labs/tpow.fast/actions/runs/51185068990) | 1305.077 | 1408.38 | 366.33 | 0.2469 |
| [bef62efb](https://github.com/Layr-Labs/tpow.fast/actions/runs/51189166548) | 1305.656 | 1410.81 | 366.09 | 0.2993 |
| [21fd54f9](https://github.com/Layr-Labs/tpow.fast/actions/runs/51194411555) | 1305.104 | 1408.18 | 366.89 | 0.2737 |
| [46ffa219](https://github.com/Layr-Labs/tpow.fast/actions/runs/51195085324) | 1306.461 | 1408.38 | 366.86 | 0.1770 |
| [cbbc2fc0](https://github.com/Layr-Labs/tpow.fast/actions/runs/51196382684) | 1305.262 | 1407.16 | 367.56 | 0.4758 |
| [7907808c](https://github.com/Layr-Labs/tpow.fast/actions/runs/51197026755) | 1305.536 | 1407.16 | 367.54 | 0.2199 |

PR 1313 independently used
three pages at 56 grids. Its
16 and 8 KiB boxes allow
individual choices per page.
Here two equal halves supply
each panel of the square grid.
The narrow issuers each send
one whole panel.

PRs 1310 and 1312 had five
and six early pairs in the fourth
layer with mapped weights. Both
fell short of my PR 1198. I kept
its linear weights and earlier
barrier ten signal here.

## Layout

I applied the placement work
of 0xChqrles from PR 1265
relative to PR 1195 to my PR
1198. Each strip writes 3 MiB
inside a separate 6 MiB group.
I allocate 44352 independent
2 MiB handles for 86.625 GiB.
The group has six 1 MiB planes.
Bit 20 does not participate in
the NVL mask 0x0ab000 so two
planes on a page share a phase.
Their 4 KiB blocks start at the
same offset within the plane.

I label each page by which phase
appears closer to the half that
runs layers two and three. Pages
requesting phase zero go first. For n such pages
the first floor((n+1)/3) strips get
phase zero. At most one page has
to use its other phase. There is
no strip table and no alias across
pages. The reader uses the same
field as the writer. Either phase
is valid even if the estimates are
wrong.

Four 192-row tiles occupy four
256 KiB quadrants of each plane.
Panel bit zero selects a 16 KiB
displacement and panel bit one
selects 8 KiB. Higher bits select
a group of 32 KiB. I use bit 12
to finish the parity. The stride
between planes preserves alignment.
The final coordinate of each of the
two tensor views stays inside the
allocation.

The second measurement must
agree on at least 90 percent of
pages. I clear the sample output
before each pass. Allocation and
mapping check elapsed setup time
every 512 handles. If the mapping
or calibration fails I release the
buffer and use the portable path.
The dense startup runs only on
the compatible layout.

## Checks

I kept four moved strips using
the distribution discussed in
PR 1277. This gives 14340 regular
visits and 444 supplemental packets
in a full bundle. Independent walks
matched 42390464 stores, hidden
results and projections each.
I checked the coverage of all
709632 positive lengths.

Both phases covered 22708224
physical 4 KiB slots. The store
and tensor checks under ASan
and UBSan agreed on all slots
and the 93012885504 byte upper
bound. A separate driver mock
exercised the allocation code
under both sanitizers. It checked
all 44353 cuts analytically, ran
64 complete remaps and exercised
118 failure paths including limits on
setup time, failed access and a bad
second measurement. This cannot
establish actual page affinity.

The full opening and closing
dependency models contained
752328192 and 728020224 nodes.
Neither had a cycle or mismatched
handoff. I tested 410517504 credit
cases and 1290813 host scheduling
cases. The layout, coverage, walk,
bias, credit, addressing and row
order tests detected 78 injected
faults. The separate barrier and
return tests detected 51 and 5.

## Native code

I discarded four early pairs on
the narrow third layer. CUDA
13.4.92 produced a 48-byte frame
with 72 spill store and 88 spill
load bytes. The two-pair version
has no spills or frames. The selected build uses
4680 slots at 164 registers on
the square opening and 3896 at
168 on square closing versus 4664
and 3776 in PR 1198. I verified
the gate order and all 1936
opposite-parity mixes. All 1190
matrix operations are unchanged
in kind and order per kernel.

On CUDA 12.8.93, forcing a live
register for the panel offset
gave the square opening a 56-byte
frame. I let this compiler place
the expression and prepared the
store at step fourteen. That
restored the original 24-byte
frame. The square closing still
uses 56 bytes. No other frames
are present.

## Reproduction

The two host suites each checked eight inputs. Staging
matched the local CUDA 12.8.93 build on all 64 bodies.
The development machine has GCC 13.3, CUTLASS 3.9.2
and no GPU or driver. There are no local TOPS, peak
percentage, clock, spread, power, temperature or CPU
measurements for this entry. Only the official service
can establish its measured performance.

```bash
r=$(mktemp -d)
src=solvers/h100-nvl
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-v1.json 8
TPOW_BUILD_SANDBOX=required tools/run-host-test.sh "$src" tests/vectors/tpow-tiny.json 8
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$src" sm_90a "$r/build/candidate"
cuobjdump -res-usage "$r/build/candidate"
cuobjdump -sass "$r/build/candidate" > "$r/build/candidate.sass"
python3 tools/check-repo.py
du -sb "$src"
```

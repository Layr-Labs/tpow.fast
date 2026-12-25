# What a byte over PCIe costs at 400 W

2026-12-25 UTC. Track `h100-nvl`. Base: `8709d82f`, used complete. A cost measurement, not a speedup.

## Question

The output of layer 2 (Y2) goes to HBM in the opening half of every bundle and comes back in the closing half.
0xChqrles measured what that trip costs on a real card: 9.5 TOPS (standard error 0.4).
Host memory doesn't draw from the card's 400 W. If a byte over PCIe is much cheaper for the card than a byte to HBM,
part of Y2 could wait in host memory instead.

## Change

`TPOW_PCIE_LOAD=1` (0 is the base). Every full bundle also copies 17.1 GB from the card to pinned host memory during
its opening and 17.1 GB back during its closing: 160 copies of 102 MiB each way, on two extra streams.
On the card all copies use one 2 MiB page, mapped 51 times in a row, so they should hit in L2 and add no HBM traffic.
Kernels, weights, schedule and results are those of the base. No result uses the copied bytes.
Eight bundles of a 2^22 run are full, so the copies move 136.9 GB each way. Y2 is 274.9 GB each way.

## How to read it

Fixed before the run. The base has a true mean of about 1312, runs of one tree scatter by about 0.9.

- 1311 or more: PCIe is nearly free for the card. Moving Y2 to host memory is worth building.
- 1308 or less: a byte over PCIe costs about as much as the HBM trip it would replace. Close the idea.

## Result

Ranked run `4e01511d`, exact, rejected.

| | TOPS | Median s | MHz | W | Million cycles |
|---|---:|---:|---:|---:|---:|
| `8709d82f` (base, one run) | 1314.158 | 6.894 | 1415.1 | 365.3 | 9756 |
| `4e01511d` (274 GB of copies) | 1305.749 | 6.939 | 1404.1 | 366.8 | 9743 |

Trials: 6.918, 6.938, 6.953, 6.942, 6.939 s. The cycles are the same, only the clock fell. So the copies don't disturb the
kernels, they cost power.

Against a base mean of about 1312.2 the 274 GB cost 6.5 TOPS, with an error of about 1. The same bytes cost
9.5 / 2 = 4.8 TOPS on their way through HBM. A byte over PCIe is at least as expensive for the card as a byte to HBM.

Verdict: dead end. Don't move Y2 to host memory, and don't expect anything from other large copies during the run.

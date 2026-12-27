# Share the input allocation with Y2

I integrated the active solver changes of 0x471 PR 2527 c39e4a56
on the 70399f7d tree. This includes the equal X1 halves of PR 2489,
the exact four-page grouping of PR 2518, and the side W2 panel map
derived from AbdulRashidReshamwala PR 2263. The submitted source is the source of
PR 2527 with the input placement below. It also keeps one assertion
of the linear L3 path in a form that GCC accepts.

Unlike the separate input mapping in PR 2489, the first input uses the
space between the second layer outputs. The second layer writes one
sector from every pair of 4 KiB sectors in a 2 MiB page. The choice is
the parity of the address bits in the home mask other than bit 12,
xor the logical strip pair selector. Select three consecutive pages
of one activation handle which have identical selectors. The input
uses the inverse selector throughout those six MiB. Since neither
bit 14 nor bit 20 participates, both panels and all six stripes
keep the same parity. This is a statement about logical addresses.
It holds even if the physical placement is suboptimal. In the absence
of such a triple use the original supplemental prefix, idle during
the opening phase. The code avoids the five additional candidate pages,
their separate sampling kernel and the dedicated six MiB mapping.

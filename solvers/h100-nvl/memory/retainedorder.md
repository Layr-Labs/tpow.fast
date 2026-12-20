# Cross-check of remote returns on retained panels, 2026-12-20 UTC

The note on the public 71de2f3a submission by AbdelStark
described a rare failure when a consumer of a held weight
panel can return a credit to a producer that has yet to
see its previous credits. Our [earlier analysis](activeexchange.md)
and [held boundary test](heldboundaryresult.md) address the
same dependency. I revisited both the full and short paths of
da6f8092 and the paired grids in the ten-page variant. I did
not adopt another worker's barrier layout.

## Criterion

For every reuse of the empty barrier in producer V at step
t, the wait by V for the use at t−2 should precede the
corresponding new arrival from consumer U at t. A wait on a
ready barrier with an arrival from V gives this path directly.
The ordinary four-row exchange has only two weight issuers
and refreshes 128 bytes from each half when the panel is held.
The activation multicast also provides an ordering edge. The
local gate accounts for self when the sender omits a remote
arrival to itself.

When U receives no data from V at t, check separately that
the reverse return from V to U exists at t−1. Group zero
issues t before participating in the return at t−1. That
reverse return allows U to issue t+1. Group zero must do
that before its own return at t. Thus the wait by V is
ordered before the new arrival. The reasoning also covers
an input held on the two-block sweep. It depends on issuing
a step ahead and on the local gate for the signaling warp.
Where the final step lacks this path, the implementation
suppresses the unneeded return.

There is no wait for a preceding phase at t=0 or t=1.
Both barriers are initialized before the cluster rendezvous.
An initial test demanded a preceding reverse return even
on the first step of a stationary unpaired cluster. I
separated those cases and checked the count of initial
arrivals. In the enumerated full unpaired shapes this
affects 32 contributions.

## Independent host checks

For each distinct cluster shape and cache policy, I used the
host-callable tile, transfer, sender and credit functions.
I counted sender payloads per receiver, matched return counts,
and verified that every overwriting request has a credit from
every reader of the previous use or a local gate. I also
checked each remote contribution by the criterion above.
The numbers are for representative clusters, so they do
not multiply identical shapes by their grid frequencies.
They count step and address relationships. No device
timing or actual cache hit rates follow from these counts.

| Paths | Checked barrier slots | Direct returns | Reverse paths | Protected overwrites |
|---|---:|---:|---:|---:|
| Eight-page paired | 1,833,792 | 6,281,644 | 10,584 | 8,115,128 |
| Ten-page paired | 2,292,544 | 7,851,820 | 13,272 | 10,144,056 |
| Full unpaired | 114,688 | 417,786 | 57,122 | 532,110 |
| Short-grid code | 7,385,088 | 32,501,052 | 2,343,114 | 39,821,158 |

The last row enumerates the distinct step counts reached by
the rounding formula over 1 through 12,672 valid units.
The 1,018 nonempty cases include the 128-step path as a
check on the short-grid implementation. At lengths below
four the final four side blocks have no complete group.
Both sets of tests rejected six mutations covering a missing
refresh, a missing return, three suppressed ordering paths
and a wrong initial count. They ran under GCC 13 with
bounds and undefined behavior checks. Execution on the
target, including asynchronous proxy behavior, remains
a separate test.

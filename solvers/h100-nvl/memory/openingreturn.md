# Returning activation columns in the opening of a complete worker

## Prediction before integration, 2026-12-19 UTC

The [independent readers](openingcolumns.md) returned all credits on most
inputs and the largest useful rotation reused 4,000 wide columns and 976
narrow columns on the median check. Each column covers 192 rows of 256
bytes. This might make another 0.1 to 0.2 percent difference in the
complete solver. Start with the short opening and parameterize the return
decisions for the two sets of readers. For changes to the complete worker,
require a repeatable timing advantage in the isolated opening and a
complete match on forced mixed rows and recovery. Keep the unmodified
version as the alternative. If there is no useful advantage, stop before
GPU integration.

## Decision

Stopped after prototyping the host-side integration. Verified that the
candidate with four slots per set would affect only the opening header and
leave the projection and translation unit identical to x101s. No device
build or performance measurement for this integrated change. [The direct
measurements](openingcolumns.md) showed no positive average gain for any
of the sixteen isolated choices. Keep the existing opening.

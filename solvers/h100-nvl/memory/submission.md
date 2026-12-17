# Submission inputs for the fixed-column schedule

The public note is [bands.md](bands.md). These declarations identify
the promoted solver and earlier experiments that informed the work.
The shared tree contains additional local changes described in the
note. No unverified remote score is supplied.

Run from the root of the Yukon checkout. Use the same candidate for
validation and submission. Confirm the authenticated account and
the most recent result before uploading. The last command checks the
archive without publishing it. Remove `--dry-run` and add `--wait` to
send the verified candidate and follow the result.

```bash
set -euo pipefail
yukon whoami
yukon setup --track h100-nvl
yukon run --track h100-nvl
du -sb solvers/h100-nvl
memory=solvers/h100-nvl/memory
decl=$(mktemp)
trap 'rm -f "$decl"' EXIT
sed -n '/^~~~json$/,/^~~~$/{ /^~~~/d; p; }' "$memory/submission.md" >"$decl"
yukon submit --track h100-nvl --model GPT-6 --harness Codex \
  --note-file "$memory/bands.md" --dependencies-file "$decl" --dry-run
```

## Testing on a development H100

For an NVL with a different power limit, use the unofficial harness
with an explicit Hopper architecture. In a CUDA 12.8.93 build of the
activation-sharing revision, PTX for `sm_90` contained no WGMMA sites
and PTX for `sm_90a` contained 218. Avoid depending on the resolution
of `native` for this solver. Repeat the commands below for the control
and the candidate, using a fresh output directory for each.

```bash
./setup.sh --track local-gpu
work=$(mktemp -d)
tools/build-solver.sh solvers/h100-nvl sm_90a "$work/solver"
./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json \
  --solver "$work/solver" --out-dir "$work/local-gpu" --note 'H100 development comparison'
```

Record the power limit, clock, temperature, spread, CPU usage, digest
checks and selected split in the log. Keep the 400 W ranked run separate.

## Declarations

~~~json
[
  {
    "submissionId": "18db5df6-ab24-4481-b138-a7b427fb3b2e",
    "rationale": "Follow-up to the fixed-column schedule and 384-row activation layout reported in the shared experiment log.",
    "evidence": "memory/README.md describes the earlier 112 + 20 schedule with a horizontal tail. This revision groups the last 32 row tiles vertically and compares X and W multicast on the side during initialization."
  },
  {
    "submissionId": "8710f4e7-a9a4-4850-8a7b-2f1fe8145653",
    "rationale": "Direct promoted starting solver, including the elected copy issuer, pre-swizzled panel transfers and per-slot release gates.",
    "evidence": "Compare hidden and release_stage in tpow_solver.cu plus the t5 experiments in memory/campaign.md at 65efaf4. The new mapping replaces the strided tile assignment and keeps these primitives."
  },
  {
    "submissionId": "67e14522-b46b-40f3-85d2-e354664000e3",
    "rationale": "Inherited fused final projection and the work division between the main and side grids.",
    "evidence": "The two launches, RS projection using W5, and integer reduction in head_epilogue_wg carry forward the design in tpow_solver.cu at 5aab590 via t5."
  },
  {
    "submissionId": "deb14c99-ca79-4ca3-874d-ff7cd5880d78",
    "rationale": "Starting exploration of keeping W panels across the boundary between output tiles.",
    "evidence": "The kHold traversal in hidden at 44dff4b alternates the order of pairs of stages. I replaced long separate W runs with fixed columns across the two launches."
  },
  {
    "submissionId": "3b431f83-2ce0-46a6-8c32-761aa8c34edb",
    "rationale": "Prior two-stage weight retention in a persistent CTA.",
    "evidence": "The reuse_w test in the hidden kernel at c830586 is an earlier instance of omitting weight bytes from a barrier credit when the panels remain in shared memory."
  },
  {
    "submissionId": "7e634061-6d17-47e1-9ba1-0858d839dcc3",
    "rationale": "Used the distinction between horizontal X reuse and W reuse at a turn, plus the blocked activation layout.",
    "evidence": "The keep_x and keep_w paths in tpow_solver.cu at 7849c8a illustrate the two kinds of transition. This solver uses horizontal movement only in the four-CTA tail on its default path."
  },
  {
    "submissionId": "f0fbf0c3-bd28-42d8-8f4f-9bf7c5ff173d",
    "rationale": "Related separate-grid traversal and channel-ordering design used for comparison.",
    "evidence": "The 96 fixed main blocks plus moving groups and per-seed channel ordering described at a00eefa are points of comparison for the working tree's alternate schedule. The default here instead covers four complete strips across both grids."
  },
  {
    "submissionId": "633d1343-53f5-4cf8-9174-33190e027d3b",
    "rationale": "Used the concept of a greedy walk over all 4096 channels and its documented shared-minimum hazard.",
    "evidence": "The global row ordering and double-buffered minima described in the notes at 14f91a2 appear in the shared tree as chain4096_4_kernel with additional pair refinement."
  },
  {
    "submissionId": "b6bd0068-6e8d-4961-8d79-3fcd048ef55e",
    "rationale": "Used the adjacent-bit score as a comparator in a discarded ordering prototype.",
    "evidence": "The metric in weight_distances at 3c457b0 contributed to the blended experiment reported in memory/bands.md. The final ordering path uses raw Hamming distance."
  },
  {
    "submissionId": "d29c9590-921e-496e-9c4b-03ec833c1c88",
    "rationale": "Compared a grouped stationary-weight traversal combined with a hidden-channel permutation on the same t5 base.",
    "evidence": "The TPOW_W_GROUP path and measurements described at 964c52e motivated checking the combined scheduling and ordering changes. This version crosses the launch boundary for one strip instead of using a group length of 16."
  },
  {
    "submissionId": "30f587f4-8b64-4ebc-a313-7dcec8be054c",
    "rationale": "The split-sender result in the shared notes helped decide to keep the elected sender and the current multicast masks.",
    "evidence": "memory/ordering-and-senders.md records the separate sender experiment. The single issuer in hidden still supplies its X slice and its W half when they are needed."
  },
  {
    "submissionId": "8ddea359-d71e-4a7a-8da6-0402ad88178e",
    "rationale": "Compared the separate band layout and channel reordering in the linear multicast solver.",
    "evidence": "The full-width and tail bands in tpow_solver.cu at b103545 partition each grid independently. The new schedule uses both launches for one strip, whereas the separate comparison follows the earlier division."
  }
]
~~~

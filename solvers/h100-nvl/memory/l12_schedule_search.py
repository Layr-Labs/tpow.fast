#!/usr/bin/env python3
"""Offline L12 schedule search, legality checks, SASS dedup and resource screening.

This file lives under memory/ and is never part of the ranked runtime.  It uses
the solver's compile-time L12 hooks (l12_sched_variant.h / -D defines) to:

  1. generate L12 schedule variants (epilogue turn order, stagger, gates,
     bias keep/borrow, W16 issue placement, L1 polling, W2 refresh),
  2. reject illegal schedules with the same rules the solver enforces
     (own_complete, macro ranges, JOIN/EARLY under TPOW_OWN_END, gate model,
     and the 2-stage ring dependency order),
  3. compile each legal variant with the ranked CUDA flags,
  4. deduplicate variants by normalized L12 SASS (cuobjdump -sass),
  5. screen resource usage (cuobjdump -res-usage: REG/STACK/LOCAL/SHARED),
  6. rank survivors and optionally apply one to l12_sched_variant.h.

Examples:
  # self-test the legality model, no compiler needed
  python3 solvers/h100-nvl/memory/l12_schedule_search.py model-check

  # generate 24 legal variants (headers + manifest), no compiler needed
  python3 solvers/h100-nvl/memory/l12_schedule_search.py enumerate \
      --solver-dir solvers/h100-nvl --out results/l12_schedule_search --max-variants 24

  # compile + SASS dedup + resource screen (CUDA 13.4)
  python3 solvers/h100-nvl/memory/l12_schedule_search.py screen \
      --solver-dir solvers/h100-nvl --cutlass-dir third_party/cutlass \
      --nvcc /usr/local/cuda-13.4/bin/nvcc \
      --cuobjdump /usr/local/cuda-13.4/bin/cuobjdump \
      --out results/l12_schedule_search --jobs 8 --max-reg 168

  # select a survivor for the next ranked build
  python3 solvers/h100-nvl/memory/l12_schedule_search.py apply \
      --solver-dir solvers/h100-nvl --out results/l12_schedule_search --id 7
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import random
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass, field
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

# ---------------------------------------------------------------------------
# Solver defaults (must match tpow_solver.cu under TPOW_OWN_END=1)
# ---------------------------------------------------------------------------

TURN_L1_DEFAULT = "A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7W0Z5Z6Z7"
TURN_L2_DEFAULT = TURN_L1_DEFAULT
TURN_MID_DEFAULT = "A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0Z2A4B0L6Z3A5B0L7S4S5Z4A6B0Z5A7W0S6S7Z6Z7"
TURN_SIDE_DEFAULT = TURN_MID_DEFAULT

DEFAULTS: Dict[str, object] = {
    "TPOW_OWN_END": 1,
    "TPOW_TURN_L1": TURN_L1_DEFAULT,
    "TPOW_TURN_L2": TURN_L2_DEFAULT,
    "TPOW_TURN_MID": TURN_MID_DEFAULT,
    "TPOW_TURN_SIDE": TURN_SIDE_DEFAULT,
    "TPOW_JOIN_L1": 1,
    "TPOW_JOIN_L2": 1,
    "TPOW_JOIN_MID": 1,
    "TPOW_JOIN_SIDE": 1,
    "TPOW_KEEP_L1": 11,
    "TPOW_KEEP_L2": 11,
    "TPOW_KEEP_MID": 8,
    "TPOW_KEEP_SIDE": 8,
    "TPOW_BORROW_L1": 14,
    "TPOW_BORROW_L2": 14,
    "TPOW_BORROW_MID": 14,
    "TPOW_BORROW_SIDE": 14,
    "TPOW_GATE_L1": 0,
    "TPOW_GATE_L2": 0,
    "TPOW_GATE_MID": 0,
    "TPOW_GATE_SIDE": 0,
    "TPOW_EARLY_L1": 0,
    "TPOW_EARLY_L2": 0,
    "TPOW_EARLY_MID": 0,
    "TPOW_EARLY_SIDE": 0,
    "TPOW_STAGGER_T": 15,
    "TPOW_POLL_L1": 4,
    "TPOW_W2_REFRESH": 0,
    "TPOW_W16_ISSUE": 0,
}

# Knobs that change L12 generated code in the active pipe path.  JOIN/EARLY
# are deliberately not varied: TPOW_OWN_END + own_epilogue requires JOIN=1 and
# EARLY=0 for every routed L12 role.
SEARCH_AXES: Dict[str, List[object]] = {
    # L34 kAdvL4 static_assert requires STAGGER_T == 15 in this tree.
    "TPOW_STAGGER_T": [15],
    "TPOW_KEEP_L1": [11, 10, 12, 9, 8],
    "TPOW_KEEP_L2": [11, 10, 12, 9, 8],
    "TPOW_BORROW_L1": [14, 13, 15, 0],
    "TPOW_BORROW_L2": [14, 13, 15, 0],
    "TPOW_GATE_L1": [0, 1, 2, 4, 8, 16, 3, 5, 6, 9, 10, 12, 17, 20, 24, 31],
    "TPOW_GATE_L2": [0, 1, 2, 4, 8, 16, 3, 5, 6, 9, 10, 12, 17, 20, 24, 31],
    "TPOW_POLL_L1": [4, 2],
    "TPOW_W2_REFRESH": [0, 1, 8, 2, 4, 15],
    "TPOW_W16_ISSUE": [0, 1, 2, 4, 3, 5, 6, 7],
}

# ---------------------------------------------------------------------------
# Legality checks (mirror tpow_solver.cu / schedule.cuh)
# ---------------------------------------------------------------------------


def turn_legal(turn: str, bias_pairs: int) -> Tuple[bool, str]:
    """Exact Python mirror of own_complete<Role4>(bias_pairs)."""
    if not isinstance(turn, str) or len(turn) % 2 != 0:
        return False, "turn string length is not even"
    load = [False] * 8
    total = [False] * 8
    store = [False] * 8
    start = [False] * 8
    wait = False
    for i in range(0, len(turn), 2):
        op, c = turn[i], turn[i + 1]
        if c < "0" or c > "7":
            return False, f"bad part index {c!r} at {i + 1}"
        x = ord(c) - ord("0")
        if op == "L":
            if load[x]:
                return False, f"duplicate L{x}"
            load[x] = True
        elif op == "A":
            if total[x] or (4 * x + 3 >= bias_pairs and not load[x]):
                return False, f"A{x} before its load / duplicate sum"
            total[x] = True
        elif op == "S":
            if store[x] or not total[x & ~1] or not total[x | 1]:
                return False, f"S{x} before both sums / duplicate store"
            store[x] = True
        elif op == "Z":
            if start[x] or not total[x]:
                return False, f"Z{x} before its sum / duplicate start"
            start[x] = True
        elif op == "W":
            if wait or x != 0:
                return False, "duplicate or non-zero W"
            wait = True
        elif op == "B":
            pass
        else:
            return False, f"unknown op {op!r}"
    if not all(store):
        return False, "missing S part"
    if not all(start):
        return False, "missing Z part"
    if not wait:
        return False, "missing W0"
    return True, "ok"


def stage_order_legal(order: Sequence[int]) -> Tuple[bool, str]:
    """Legality of a permutation of the 16 L12 pipeline stages.

    Stage t waits ready[t % 2] (arrival from issue_step(t), issued at stage t-1)
    and issue_step(t+2) at stage t+1 waits the empty barrier released by stage
    t.  Hence pos[t] must follow pos[t-1] and pos[t-2]; only identity survives.
    """
    if sorted(order) != list(range(16)):
        return False, "not a permutation of 0..15"
    pos = {t: i for i, t in enumerate(order)}
    for t in range(1, 16):
        if pos[t] <= pos[t - 1]:
            return False, f"stage {t} before stage {t - 1} (ready dependency)"
    for t in range(2, 16):
        if pos[t] <= pos[t - 2]:
            return False, f"stage {t} before stage {t - 2} (empty-ring dependency)"
    return True, "ok"


def gate_legal(gate: int) -> Tuple[bool, str]:
    """Model L12 warpgroup gates (bits 1,2,4,8,16) as a precedence graph.

    gate_wait<Who> is executed by warpgroup Who; gate_open<Who> by warpgroup
    Who.  Stage t=0 waits: bit2 wg1 waits wg2 end(0); bit4 wg0 waits wg1 end(0).
    Stage t=1 waits: bit8 wg2 waits wg0 end(0); bit16 wg1 waits wg2 end(1).
    bit1 wg2 waits wg0 end(15) of the previous iteration (cross-iteration, no
    same-iteration cycle).  A cycle in the intra-iteration graph is a deadlock.
    """
    if not (0 <= gate <= 31):
        return False, "gate mask out of range 0..31"
    edges: Dict[Tuple[int, int, str], List[Tuple[int, int, str]]] = {}

    def node(wg: int, t: int, ph: str) -> Tuple[int, int, str]:
        return (wg, t, ph)

    def edge(a: Tuple[int, int, str], b: Tuple[int, int, str]) -> None:
        edges.setdefault(a, []).append(b)

    for wg in range(3):
        for t in range(16):
            edge(node(wg, t, "s"), node(wg, t, "e"))
            if t + 1 < 16:
                edge(node(wg, t, "e"), node(wg, t + 1, "s"))
    if gate & 2:   # wg1 waits at start(0) for wg2 open at end(0)
        edge(node(2, 0, "e"), node(1, 0, "s"))
    if gate & 4:   # wg0 waits at start(0) for wg1 open at end(0)
        edge(node(1, 0, "e"), node(0, 0, "s"))
    if gate & 8:   # wg2 waits at start(1) for wg0 open at end(0)
        edge(node(0, 0, "e"), node(2, 1, "s"))
    if gate & 16:  # wg1 waits at start(1) for wg2 open at end(1)
        edge(node(2, 1, "e"), node(1, 1, "s"))
    # bit1 crosses the iteration boundary: end(15,wg0) -> start(0,wg2) next
    # iteration; it can never close a cycle inside one iteration.

    visiting, done = set(), set()

    def visit(n: Tuple[int, int, str]) -> bool:
        if n in done:
            return True
        if n in visiting:
            return False
        visiting.add(n)
        for m in edges.get(n, ()):
            if not visit(m):
                return False
        visiting.remove(n)
        done.add(n)
        return True

    for n in list(edges.keys()):
        if not visit(n):
            return False, f"gate cycle at {n}"
    return True, "ok"


def variant_legal(cfg: Dict[str, object]) -> Tuple[bool, List[str]]:
    """Full compile-time legality check for one L12 variant configuration."""
    reasons: List[str] = []
    for name in ("TPOW_KEEP_L1", "TPOW_KEEP_L2", "TPOW_KEEP_MID", "TPOW_KEEP_SIDE"):
        v = int(cfg[name])
        if not (0 <= v <= 32):
            reasons.append(f"{name}={v} outside 0..32")
    for name in ("TPOW_JOIN_L1", "TPOW_JOIN_L2", "TPOW_JOIN_MID", "TPOW_JOIN_SIDE"):
        v = int(cfg[name])
        if not (0 <= v <= 3):
            reasons.append(f"{name}={v} outside 0..3")
    for name in ("TPOW_GATE_L1", "TPOW_GATE_L2", "TPOW_GATE_MID", "TPOW_GATE_SIDE"):
        ok, why = gate_legal(int(cfg[name]))
        if not ok:
            reasons.append(f"{name}={cfg[name]}: {why}")
    for name in ("TPOW_EARLY_L1", "TPOW_EARLY_L2", "TPOW_EARLY_MID", "TPOW_EARLY_SIDE"):
        v = int(cfg[name])
        if not (0 <= v <= 0xFFFF):
            reasons.append(f"{name}={v} outside 0..0xFFFF")
    for name in ("TPOW_BORROW_L1", "TPOW_BORROW_L2", "TPOW_BORROW_MID", "TPOW_BORROW_SIDE"):
        v = int(cfg[name])
        if v not in (0, 13, 14, 15):
            reasons.append(f"{name}={v} not in {{0,13,14,15}}")
    stagger = int(cfg["TPOW_STAGGER_T"])
    if not (0 <= stagger < 16):
        reasons.append(f"TPOW_STAGGER_T={stagger} outside 0..15")
    elif stagger != 15:
        reasons.append("TPOW_STAGGER_T must be 15 (L34 kAdvL4 static_assert)")
    if int(cfg["TPOW_POLL_L1"]) not in (2, 4):
        reasons.append("TPOW_POLL_L1 not in {2,4}")
    if not (0 <= int(cfg["TPOW_W2_REFRESH"]) <= 15):
        reasons.append("TPOW_W2_REFRESH outside 0..15")
    if not (0 <= int(cfg["TPOW_W16_ISSUE"]) <= 7):
        reasons.append("TPOW_W16_ISSUE outside 0..7")

    # own_complete mirror for all four L12 roles.
    turn_keep = [
        ("TPOW_TURN_L1", "TPOW_KEEP_L1"),
        ("TPOW_TURN_L2", "TPOW_KEEP_L2"),
        ("TPOW_TURN_MID", "TPOW_KEEP_MID"),
        ("TPOW_TURN_SIDE", "TPOW_KEEP_SIDE"),
    ]
    for turn_name, keep_name in turn_keep:
        ok, why = turn_legal(str(cfg[turn_name]), int(cfg[keep_name]))
        if not ok:
            reasons.append(f"{turn_name} illegal with {keep_name}: {why}")

    # In tpow_solver.cu, when TPOW_OWN_END is on and turn_len > 1, the L12
    # epilogue is own_epilogue, which static_asserts kJoin == 1 && kEarlyBias == 0.
    if int(cfg["TPOW_OWN_END"]) != 0:
        for role, join_name, early_name in (
            (0, "TPOW_JOIN_L1", "TPOW_EARLY_L1"),
            (1, "TPOW_JOIN_L2", "TPOW_EARLY_L2"),
            (2, "TPOW_JOIN_MID", "TPOW_EARLY_MID"),
            (3, "TPOW_JOIN_SIDE", "TPOW_EARLY_SIDE"),
        ):
            turn = str(cfg[f"TPOW_TURN_{['L1','L2','MID','SIDE'][role]}"])
            if len(turn) >= 2:
                if int(cfg[join_name]) != 1:
                    reasons.append(f"{join_name}={cfg[join_name]} must be 1 under TPOW_OWN_END")
                if int(cfg[early_name]) != 0:
                    reasons.append(f"{early_name}={cfg[early_name]} must be 0 under TPOW_OWN_END")

    # Early mask: low byte and high byte are disjoint by construction, but keep
    # the explicit solver assert (kAdd14 & kAdd13) == 0 and kAdd13 < 256.
    for role in ("L1", "L2", "MID", "SIDE"):
        early = int(cfg[f"TPOW_EARLY_{role}"])
        add14, add13 = early & 255, early >> 8
        if (add14 & add13) != 0 or add13 >= 256:
            reasons.append(f"TPOW_EARLY_{role}={early} has overlapping add bits")
    return (len(reasons) == 0), reasons


# ---------------------------------------------------------------------------
# Schedule variant generation
# ---------------------------------------------------------------------------


def split_turn(turn: str) -> List[str]:
    if len(turn) % 2:
        return []
    return [turn[i:i + 2] for i in range(0, len(turn), 2)]


def join_turn(parts: Sequence[str]) -> str:
    return "".join(parts)


def turn_heuristic(turn: str) -> Tuple[int, int, str]:
    """Prefer W0 late (hide next-tile wait behind S/Z work), then lexicographic."""
    parts = split_turn(turn)
    wpos = next((i for i, p in enumerate(parts) if p.startswith("W")), -1)
    return (wpos, len(turn), turn)


def generate_turn_pool(count: int = 6, depth: int = 2) -> List[str]:
    """Generate legal L12 epilogue turn schedules by legality-filtered swaps.

    We search with the strictest KEEP (8): a turn legal for bias_pairs=8 is
    legal for every KEEP in 8..32 (own_complete only relaxes load checks).
    """
    start = TURN_L1_DEFAULT
    seen = {start}
    frontier = [start]
    for _ in range(depth):
        nxt: List[str] = []
        for turn in frontier:
            parts = split_turn(turn)
            for i in range(len(parts) - 1):
                cand = parts[:]
                cand[i], cand[i + 1] = cand[i + 1], cand[i]
                s = join_turn(cand)
                if s not in seen and turn_legal(s, 8)[0]:
                    seen.add(s)
                    nxt.append(s)
        frontier = nxt
        if not frontier:
            break
    ranked = sorted(seen, key=turn_heuristic, reverse=True)
    # Always keep the baseline first, then the best legal alternatives.
    out = [start]
    for t in ranked:
        if t not in out:
            out.append(t)
        if len(out) >= count:
            break
    return out


def canonical_defines(defines: Dict[str, object]) -> Tuple[Tuple[str, str], ...]:
    return tuple(sorted((k, str(v)) for k, v in defines.items()))


def generate_variants(max_variants: int, seed: int, turn_pool_size: int,
                      strategy: str) -> Tuple[List[Dict[str, object]], Dict[str, int]]:
    """Return legal variants including the baseline as id 0.

    strategy:
      neighbors: baseline + every legal single-axis change + pairwise/random fill
      random:    deterministic random sampling (baseline first)
      grid:      cartesian product (only sensible for small --max-variants)
    """
    rng = random.Random(seed)
    turn_pool = generate_turn_pool(turn_pool_size)
    axes = dict(SEARCH_AXES)
    axes["TPOW_TURN_L1"] = turn_pool
    axes["TPOW_TURN_L2"] = turn_pool

    rejected = 0
    rejected_reasons: Dict[str, int] = {}
    seen = set()
    variants: List[Dict[str, object]] = []

    def try_add(overrides: Dict[str, object]) -> bool:
        nonlocal rejected
        cfg = dict(DEFAULTS)
        cfg.update(overrides)
        ok, reasons = variant_legal(cfg)
        if not ok:
            rejected += 1
            for r in reasons:
                key = r.split("=")[0].split(":")[0]
                rejected_reasons[key] = rejected_reasons.get(key, 0) + 1
            return False
        # Store only the non-default defines; baseline is empty.
        eff = {k: v for k, v in overrides.items() if str(v) != str(DEFAULTS.get(k))}
        key = canonical_defines(eff)
        if key in seen:
            return False
        seen.add(key)
        variants.append(eff)
        return True

    try_add({})
    if max_variants <= 1:
        return variants, rejected_reasons

    if strategy == "grid":
        keys = list(axes.keys())
        # deterministic mixed-radix walk, capped at max_variants
        def walk(i: int, cur: Dict[str, object]) -> None:
            if len(variants) >= max_variants:
                return
            if i == len(keys):
                if cur:
                    try_add(cur)
                return
            k = keys[i]
            for v in axes[k]:
                if len(variants) >= max_variants:
                    return
                cur[k] = v
                walk(i + 1, cur)
                cur.pop(k, None)
                if i == len(keys) - 1 and len(variants) >= max_variants:
                    return
        walk(0, {})
        return variants, rejected_reasons

    # Single-axis legal neighbours, round-robin across axes so the first
    # screen covers turn order, stagger, gates, keep/borrow and issue knobs
    # instead of exhausting one axis.
    axis_items = list(axes.items())
    nondefault = {
        k: [v for v in vals if str(v) != str(DEFAULTS[k])]
        for k, vals in axis_items
    }
    depth = 0
    while len(variants) < max_variants:
        progressed = False
        for k, _ in axis_items:
            if len(variants) >= max_variants:
                return variants, rejected_reasons
            if depth < len(nondefault[k]):
                progressed = True
                try_add({k: nondefault[k][depth]})
        if not progressed:
            break
        depth += 1

    if strategy == "neighbors":
        # Pairwise changes around the baseline and around single-axis winners.
        for i in range(len(axis_items)):
            k1, v1s = axis_items[i]
            for j in range(i + 1, len(axis_items)):
                k2, v2s = axis_items[j]
                for v1 in v1s[:4]:
                    for v2 in v2s[:4]:
                        if len(variants) >= max_variants:
                            return variants, rejected_reasons
                        if str(v1) == str(DEFAULTS[k1]) and str(v2) == str(DEFAULTS[k2]):
                            continue
                        try_add({k1: v1, k2: v2})

    # Deterministic random fill: perturb 1..4 axes, weighted to the default.
    attempts = 0
    while len(variants) < max_variants and attempts < max_variants * 100:
        attempts += 1
        overrides: Dict[str, object] = {}
        naxes = rng.choice([1, 2, 2, 3, 4])
        for k in rng.sample(list(axes.keys()), min(naxes, len(axes))):
            vals = axes[k]
            if rng.random() < 0.25:
                v = DEFAULTS[k]
            else:
                v = rng.choice(vals)
            if str(v) != str(DEFAULTS[k]):
                overrides[k] = v
        if overrides:
            try_add(overrides)
    return variants, rejected_reasons


# ---------------------------------------------------------------------------
# Variant header emission / application
# ---------------------------------------------------------------------------


def header_text(eff: Dict[str, object], variant_id: int, note: str = "") -> str:
    lines = [
        "#pragma once",
        f"// Generated by memory/l12_schedule_search.py: L12 schedule variant {variant_id}",
    ]
    if note:
        lines.append(f"// {note}")
    for k in sorted(eff):
        lines.append(f"#define {k} {eff[k]}")
    if not eff:
        lines.append("// Baseline: no overrides (all solver defaults apply).")
    return "\n".join(lines) + "\n"


def write_variant_headers(out_dir: Path, variants: List[Dict[str, object]]) -> None:
    vdir = out_dir / "variants"
    vdir.mkdir(parents=True, exist_ok=True)
    for i, eff in enumerate(variants):
        (vdir / f"variant_{i:03d}.h").write_text(header_text(eff, i))


def cmd_enumerate(args: argparse.Namespace) -> int:
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    variants, rejected = generate_variants(
        args.max_variants, args.seed, args.turn_pool, args.strategy)
    write_variant_headers(out_dir, variants)
    manifest = {
        "tool": "memory/l12_schedule_search.py",
        "strategy": args.strategy,
        "seed": args.seed,
        "max_variants": args.max_variants,
        "legal_variants": len(variants),
        "rejected_candidates": sum(rejected.values()),
        "rejected_by_reason": rejected,
        "defaults": DEFAULTS,
        "variants": [
            {"id": i, "defines": eff, "header": f"variants/variant_{i:03d}.h"}
            for i, eff in enumerate(variants)
        ],
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(f"generated {len(variants)} legal L12 variants in {out_dir} "
          f"(rejected {sum(rejected.values())} illegal candidates)")
    return 0


def cmd_apply(args: argparse.Namespace) -> int:
    out_dir = Path(args.out)
    manifest = json.loads((out_dir / "manifest.json").read_text())
    variants = manifest["variants"]
    if not (0 <= args.id < len(variants)):
        print(f"variant id {args.id} outside 0..{len(variants) - 1}", file=sys.stderr)
        return 2
    target = Path(args.solver_dir) / "l12_sched_variant.h"
    target.write_text(header_text(variants[args.id]["defines"], args.id,
                                  note=f"applied from {out_dir}/manifest.json"))
    print(f"wrote {target} (variant {args.id}: {variants[args.id]['defines'] or 'baseline'})")
    return 0


def cmd_reset(args: argparse.Namespace) -> int:
    target = Path(args.solver_dir) / "l12_sched_variant.h"
    target.write_text(
        "#pragma once\n"
        "// Offline L12 schedule-search override hook.\n"
        "// Empty by default (all solver defaults apply).\n")
    print(f"reset {target} to empty baseline hook")
    return 0


# ---------------------------------------------------------------------------
# Compile + cuobjdump SASS dedup + resource screening
# ---------------------------------------------------------------------------

L12_FUNC_RE = re.compile(r"hidden_pipe_l12|hidden_pipe_front_side")
FUNC_RE = re.compile(r"^\s*Function\s*:?\s+(\S+?)\s*:?\s*$")
RES_RE = re.compile(
    r"^\s*Function\s*:?\s+(\S+?):?\s*$")
RES_LINE_RE = re.compile(
    r"REG:(\d+)\s+STACK:(\d+)\s+SHARED:(\d+)\s+LOCAL:(\d+)")
SASS_INSN_RE = re.compile(r"^\s*/\*[0-9a-fA-F]+\*/\s*(.*?);\s*(?:/\*\s*(0x[0-9a-fA-F]+)\s*\*/\s*)?$")
SASS_CONTROL_RE = re.compile(r"^\s*/\*\s*(0x[0-9a-fA-F]+)\s*\*/\s*$")


def parse_sass(text: str) -> Dict[str, List[str]]:
    """Return {function: normalized instruction strings} from cuobjdump -sass."""
    funcs: Dict[str, List[str]] = {}
    cur: Optional[str] = None
    for line in text.splitlines():
        m = FUNC_RE.match(line)
        if m:
            cur = m.group(1)
            funcs.setdefault(cur, [])
            continue
        if cur is None:
            continue
        mi = SASS_INSN_RE.match(line)
        if mi:
            insn = " ".join(mi.group(1).split())
            # Hopper control bits (stall cycles, reuse, barriers) matter even
            # when the disassembled mnemonics and operands are identical.
            funcs[cur].append(mi.group(2) or insn)
        elif funcs[cur]:
            control = SASS_CONTROL_RE.match(line)
            if control:
                funcs[cur][-1] += control.group(1)
    return funcs


def parse_res_usage(text: str) -> Dict[str, Dict[str, int]]:
    """Return {function: {reg,stack,shared,local}} from cuobjdump -res-usage."""
    out: Dict[str, Dict[str, int]] = {}
    cur: Optional[str] = None
    for line in text.splitlines():
        m = RES_RE.match(line)
        if m:
            cur = m.group(1).rstrip(":")
            out.setdefault(cur, {})
            continue
        if cur is None:
            continue
        m2 = RES_LINE_RE.search(line)
        if m2:
            out[cur] = {
                "reg": int(m2.group(1)),
                "stack": int(m2.group(2)),
                "shared": int(m2.group(3)),
                "local": int(m2.group(4)),
            }
    return out


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode()).hexdigest()


def compile_variant(variant_id: int, header: Path, args: argparse.Namespace,
                    out_dir: Path) -> Dict[str, object]:
    solver_dir = Path(args.solver_dir).resolve()
    repo_root = solver_dir.parent.parent
    worker_dir = Path(args.worker_dir).resolve() if args.worker_dir else repo_root / "worker"
    cutlass_dir = Path(args.cutlass_dir).resolve() if args.cutlass_dir else repo_root / "third_party" / "cutlass"
    nvcc = args.nvcc
    obj_dir = out_dir / "obj"
    obj_dir.mkdir(parents=True, exist_ok=True)
    obj = obj_dir / f"variant_{variant_id:03d}.o"
    cmd = [
        nvcc, "-O3", "-std=c++17", f"-arch={args.arch}", "-lineinfo",
        "-I", str(worker_dir), "-I", str(solver_dir),
        "-I", str(cutlass_dir / "include"),
        "-I", str(cutlass_dir / "tools" / "util" / "include"),
        "--expt-relaxed-constexpr",
        "-include", str(header),
        "-c", str(solver_dir / "tpow_solver.cu"),
        "-o", str(obj),
    ]
    rec: Dict[str, object] = {
        "id": variant_id,
        "compile_cmd": " ".join(cmd),
        "compiled": False,
    }
    if args.dry_run:
        rec["dry_run"] = True
        return rec
    try:
        cp = subprocess.run(cmd, cwd=str(repo_root), capture_output=True, text=True,
                            timeout=args.compile_timeout)
    except subprocess.TimeoutExpired:
        rec["error"] = f"compile timeout after {args.compile_timeout}s"
        return rec
    rec["compile_rc"] = cp.returncode
    rec["stderr_tail"] = "\n".join((cp.stderr or "").splitlines()[-20:])
    if cp.returncode != 0 or not obj.is_file():
        rec["error"] = "nvcc failed"
        return rec
    rec["compiled"] = True
    rec["obj"] = str(obj)
    rec["obj_bytes"] = obj.stat().st_size

    # cuobjdump -sass
    cs = subprocess.run([args.cuobjdump, "-sass", str(obj)],
                        capture_output=True, text=True, timeout=args.dump_timeout)
    if cs.returncode != 0:
        rec["error"] = "cuobjdump -sass failed: " + (cs.stderr or "")[-500:]
        return rec
    (obj_dir / f"variant_{variant_id:03d}.sass").write_text(cs.stdout)
    funcs = parse_sass(cs.stdout)
    l12 = {k: v for k, v in funcs.items() if L12_FUNC_RE.search(k)}
    rec["l12_functions"] = {}
    h = hashlib.sha256()
    for name in sorted(l12):
        insns = l12[name]
        fh = sha256_text("\n".join(insns))
        rec["l12_functions"][name] = {"insns": len(insns), "sass_sha256": fh}
        h.update(name.encode() + b"\0" + fh.encode() + b"\0")
    rec["l12_sass_sha256"] = h.hexdigest()
    rec["l12_insns"] = sum(v["insns"] for v in rec["l12_functions"].values())

    # cuobjdump -res-usage
    cr = subprocess.run([args.cuobjdump, "-res-usage", str(obj)],
                        capture_output=True, text=True, timeout=args.dump_timeout)
    if cr.returncode != 0:
        rec["error"] = "cuobjdump -res-usage failed: " + (cr.stderr or "")[-500:]
        return rec
    (obj_dir / f"variant_{variant_id:03d}.res.txt").write_text(cr.stdout)
    res = parse_res_usage(cr.stdout)
    rec["resources"] = res

    # Compiler warning screening (ptxas spill / C75xx / stack).
    text = (cp.stdout or "") + "\n" + (cp.stderr or "")
    warn_lines = [ln for ln in text.splitlines()
                  if re.search(r"C75\d\d|spill|stack frame|Used \d+ registers|Local memory", ln)]
    rec["resource_log"] = warn_lines[-20:]
    bad_warn = [ln for ln in warn_lines
                if re.search(r"C75\d\d|spill|stack frame|Local memory", ln)]
    rec["bad_warnings"] = bad_warn

    l12_res = {k: v for k, v in res.items() if L12_FUNC_RE.search(k)}
    rec["l12_resources"] = l12_res
    reasons: List[str] = []
    if not l12_res:
        reasons.append("no L12 functions found in cubin/object")
    if l12.keys() != l12_res.keys() or not all(l12.values()):
        reasons.append("missing or incomplete L12 disassembly")
    if bad_warn:
        reasons.append("compiler resource warning: " + "; ".join(bad_warn[:3]))
    for name, r in l12_res.items():
        if r["reg"] > args.max_reg:
            reasons.append(f"{name}: REG {r['reg']} > {args.max_reg}")
        if r["stack"] != 0:
            reasons.append(f"{name}: STACK {r['stack']} != 0")
        if r["local"] != 0:
            reasons.append(f"{name}: LOCAL {r['local']} != 0")
        if r["shared"] > args.max_static_shared:
            reasons.append(f"{name}: SHARED {r['shared']} > {args.max_static_shared}")
    if args.screen_all_stack:
        for name, r in res.items():
            if r["stack"] != 0 or r["local"] != 0:
                reasons.append(f"{name}: STACK {r['stack']}/LOCAL {r['local']} != 0")
    rec["screen_reasons"] = reasons
    rec["screen_pass"] = len(reasons) == 0
    return rec


def cmd_screen(args: argparse.Namespace) -> int:
    out_dir = Path(args.out)
    manifest_path = out_dir / "manifest.json"
    if not manifest_path.is_file():
        print(f"missing {manifest_path}; run enumerate first", file=sys.stderr)
        return 2
    manifest = json.loads(manifest_path.read_text())
    variants = manifest["variants"]
    if args.ids:
        ids = [int(x) for x in args.ids.split(",") if x.strip()]
    else:
        ids = list(range(len(variants)))

    def run_one(i: int) -> Dict[str, object]:
        header = out_dir / variants[i]["header"]
        return compile_variant(i, header, args, out_dir)

    results: Dict[int, Dict[str, object]] = {}
    if args.jobs <= 1:
        for i in ids:
            results[i] = run_one(i)
            print(f"variant {i}: compiled={results[i].get('compiled')} "
                  f"pass={results[i].get('screen_pass')}", flush=True)
    else:
        with ThreadPoolExecutor(max_workers=args.jobs) as ex:
            futs = {ex.submit(run_one, i): i for i in ids}
            for fut in as_completed(futs):
                i = futs[fut]
                results[i] = fut.result()
                print(f"variant {i}: compiled={results[i].get('compiled')} "
                      f"pass={results[i].get('screen_pass')}", flush=True)

    # SASS dedup in id order so the baseline (id 0) is the representative.
    seen_hash: Dict[str, int] = {}
    for i in ids:
        rec = results[i]
        h = rec.get("l12_sass_sha256")
        if rec.get("compiled") and h:
            if h in seen_hash:
                rec["duplicate_of"] = seen_hash[h]
                rec["dedup"] = False
            else:
                seen_hash[h] = i
                rec["dedup"] = True
        else:
            rec["dedup"] = None

    survivors = []
    for i in ids:
        rec = results[i]
        ok = bool(rec.get("compiled")) and bool(rec.get("screen_pass")) and rec.get("dedup") is True
        rec["survives"] = ok
        if ok:
            max_reg = max((r["reg"] for r in rec.get("l12_resources", {}).values()), default=0)
            survivors.append((rec.get("l12_insns", 10**9), max_reg, i))
    survivors.sort()
    survivor_ids = [i for _, _, i in survivors]

    screening = {
        "tool": "memory/l12_schedule_search.py",
        "arch": args.arch,
        "max_reg": args.max_reg,
        "screen_all_stack": args.screen_all_stack,
        "results": {str(i): results[i] for i in ids},
        "survivors_ranked_by_insns": survivor_ids,
    }
    (out_dir / "screening.json").write_text(json.dumps(screening, indent=2, sort_keys=True) + "\n")
    (out_dir / "survivors.txt").write_text("".join(f"{i}\n" for i in survivor_ids))
    print(f"screened {len(ids)} variants: {len(survivor_ids)} survivors "
          f"(dedup dropped {sum(1 for i in ids if results[i].get('duplicate_of') is not None)})")
    if survivor_ids:
        print("survivors (id: defines):")
        for i in survivor_ids:
            print(f"  {i}: {variants[i]['defines'] or 'baseline'}")
    return 0


# ---------------------------------------------------------------------------
# Legality self-test
# ---------------------------------------------------------------------------


def cmd_model_check(args: argparse.Namespace) -> int:
    failures: List[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if cond:
            print(f"PASS {name}")
        else:
            failures.append(f"{name}: {detail}")
            print(f"FAIL {name} {detail}")

    # Baseline and defaults must be legal.
    ok, why = variant_legal(dict(DEFAULTS))
    check("defaults legal", ok, "; ".join(why))
    for role in ("L1", "L2", "MID", "SIDE"):
        turn = str(DEFAULTS[f"TPOW_TURN_{role}"])
        keep = int(DEFAULTS[f"TPOW_KEEP_{role}"])
        ok, why = turn_legal(turn, keep)
        check(f"default TURN_{role} own_complete", ok, why)
        check(f"TURN_{role} length even", len(turn) % 2 == 0, str(len(turn)))

    # own_complete rejects known-illegal permutations.
    ok, why = turn_legal("A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7W0Z5Z6Z7", 8)
    check("default legal with strict KEEP=8", ok, why)
    ok, why = turn_legal("S0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7W0Z5Z6Z7", 8)
    check("store before sums rejected", not ok, why)
    ok, why = turn_legal("A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7Z5Z6Z7", 8)
    check("missing W0 rejected", not ok, why)
    ok, why = turn_legal("Z0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7W0Z5Z6Z7", 8)
    check("Z before A rejected", not ok, why)
    ok, why = turn_legal(TURN_L1_DEFAULT, 7)
    check("default turn illegal with KEEP=7 (A0 before L0)", not ok, why)

    # Stage-order legality: identity only.
    ok, why = stage_order_legal(list(range(16)))
    check("identity stage order legal", ok, why)
    for a, b in ((0, 1), (1, 2), (2, 3), (5, 6)):
        order = list(range(16))
        order[a], order[b] = order[b], order[a]
        ok, why = stage_order_legal(order)
        check(f"swap stages {a},{b} rejected", not ok, why)

    # Gate masks: check legality and that known-good masks pass.
    for g in range(32):
        ok, why = gate_legal(g)
        if not ok:
            print(f"gate mask {g} rejected: {why}")
    check("all 0..31 gate masks modeled", all(gate_legal(g)[0] for g in range(32)),
          "unexpected gate cycle")

    # JOIN/EARLY constraints under OWN_END.
    cfg = dict(DEFAULTS); cfg["TPOW_JOIN_L1"] = 0
    ok, why = variant_legal(cfg)
    check("JOIN_L1=0 rejected under OWN_END", not ok, "; ".join(why))
    cfg = dict(DEFAULTS); cfg["TPOW_EARLY_L2"] = 1
    ok, why = variant_legal(cfg)
    check("EARLY_L2=1 rejected under OWN_END", not ok, "; ".join(why))
    cfg = dict(DEFAULTS); cfg["TPOW_BORROW_L1"] = 12
    ok, why = variant_legal(cfg)
    check("BORROW_L1=12 rejected", not ok, "; ".join(why))
    cfg = dict(DEFAULTS); cfg["TPOW_STAGGER_T"] = 14
    ok, why = variant_legal(cfg)
    check("STAGGER_T=14 rejected by L34 constraint", not ok, "; ".join(why))

    # Turn generator must only emit legal turns.
    pool = generate_turn_pool(8)
    check("turn pool non-empty", len(pool) >= 1)
    check("turn pool all legal (KEEP=8)",
          all(turn_legal(t, 8)[0] for t in pool),
          str([t for t in pool if not turn_legal(t, 8)[0]]))

    if failures:
        print(f"{len(failures)} model checks failed", file=sys.stderr)
        return 1
    print("all model checks passed")
    return 0


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)

    pe = sub.add_parser("enumerate", help="generate legal L12 schedule variants")
    pe.add_argument("--out", required=True)
    pe.add_argument("--max-variants", type=int, default=24)
    pe.add_argument("--seed", type=int, default=20261231)
    pe.add_argument("--turn-pool", type=int, default=6)
    pe.add_argument("--strategy", choices=["neighbors", "random", "grid"], default="neighbors")
    pe.set_defaults(func=cmd_enumerate)

    ps = sub.add_parser("screen", help="compile variants, dedup SASS, screen resources")
    ps.add_argument("--solver-dir", default=str(Path(__file__).resolve().parent.parent))
    ps.add_argument("--worker-dir", default=None)
    ps.add_argument("--cutlass-dir", default=None)
    ps.add_argument("--nvcc", default="nvcc")
    ps.add_argument("--cuobjdump", default="cuobjdump")
    ps.add_argument("--arch", default="sm_90a")
    ps.add_argument("--out", required=True)
    ps.add_argument("--jobs", type=int, default=min(8, os.cpu_count() or 1))
    ps.add_argument("--ids", default=None, help="comma-separated variant ids (default all)")
    ps.add_argument("--max-reg", type=int, default=168)
    ps.add_argument("--max-static-shared", type=int, default=232448)
    ps.add_argument("--screen-all-stack", action="store_true",
                    help="also require STACK=LOCAL=0 for every kernel, not only L12")
    ps.add_argument("--compile-timeout", type=int, default=600)
    ps.add_argument("--dump-timeout", type=int, default=120)
    ps.add_argument("--dry-run", action="store_true",
                    help="print compile commands without invoking nvcc")
    ps.set_defaults(func=cmd_screen)

    pa = sub.add_parser("apply", help="copy a manifest variant into l12_sched_variant.h")
    pa.add_argument("--solver-dir", default=str(Path(__file__).resolve().parent.parent))
    pa.add_argument("--out", required=True)
    pa.add_argument("--id", type=int, required=True)
    pa.set_defaults(func=cmd_apply)

    pr = sub.add_parser("reset", help="reset l12_sched_variant.h to empty baseline")
    pr.add_argument("--solver-dir", default=str(Path(__file__).resolve().parent.parent))
    pr.set_defaults(func=cmd_reset)

    pm = sub.add_parser("model-check", help="run legality-model self-tests (no compiler)")
    pm.set_defaults(func=cmd_model_check)

    return p


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())

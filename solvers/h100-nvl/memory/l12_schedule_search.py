#!/usr/bin/env python3
"""Offline L12 schedule search, legality checks, SASS dedup and resource screening.

This file lives under memory/ and is never part of the ranked runtime.  It uses
the solver's compile-time L12 hooks (l12_sched_variant.h / -D defines) to:

  1. generate dependency-constrained L12 schedules (epilogue turn order,
     stagger, gates, bias keep/borrow/persistence, descriptor update order,
     commit groups, W16 issue placement, L1 polling, W2 refresh, early dst),
  2. reject illegal schedules with the same rules the solver enforces
     (own_complete, macro ranges, JOIN/EARLY under TPOW_OWN_END, gate+stagger
     dependency graph, descriptor arithmetic chain, bias/live-range model and
     the 2-stage TMA/WGMMA ring dependency order),
  3. explore thousands of legal candidates with streaming top-k ranking and
     emit a diverse compile shortlist,
  4. compile each shortlist variant with the ranked CUDA flags,
  5. deduplicate variants by encoded L12 SASS (cuobjdump -sass instruction
     and control words) plus resource signature (cuobjdump -res-usage),
  6. screen resource usage (REG/STACK/LOCAL/SHARED), rank survivors and
     optionally apply one to l12_sched_variant.h.

Examples:
  # self-test the legality/dependency model, no compiler needed
  python3 solvers/h100-nvl/memory/l12_schedule_search.py model-check

  # explore >=4096 legal candidates and write a 32-variant compile shortlist
  python3 solvers/h100-nvl/memory/l12_schedule_search.py search \
      --out results/l12_schedule_search --candidates 4096 --shortlist 32

  # generate 24 legal variants (headers + manifest), no compiler needed
  python3 solvers/h100-nvl/memory/l12_schedule_search.py enumerate \
      --solver-dir solvers/h100-nvl --out results/l12_schedule_search --max-variants 24

  # compile shortlist + encoded SASS/resource dedup + resource screen (CUDA 13.4)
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
    "TPOW_L12_STAGGER": 15,
    "TPOW_L12_COMMIT_GROUPS": 1,
    "TPOW_L12_BIAS_PERSIST": 1,
    "TPOW_L12_DESC_UPDATE": 1,
    "TPOW_POLL_L1": 4,
    "TPOW_W2_REFRESH": 0,
    "TPOW_W16_ISSUE": 0,
    "TPOW_EARLY_T": 2,
}

# Knobs that change L12 generated code in the active pipe path.  JOIN/EARLY
# are deliberately not varied: TPOW_OWN_END + own_epilogue requires JOIN=1 and
# EARLY=0 for every routed L12 role.
SEARCH_AXES: Dict[str, List[object]] = {
    # L34 kAdvL4 static_assert requires STAGGER_T == 15; L12 has its own stage.
    "TPOW_STAGGER_T": [15],
    "TPOW_L12_STAGGER": list(range(16)),
    "TPOW_L12_COMMIT_GROUPS": [1, 0],
    "TPOW_L12_BIAS_PERSIST": [1, 0],
    "TPOW_L12_DESC_UPDATE": [1, 2, 0],
    "TPOW_KEEP_L1": [11, 10, 12, 9, 8, 7, 6, 13, 14, 5, 4, 16, 0, 32],
    "TPOW_KEEP_L2": [11, 10, 12, 9, 8, 7, 6, 13, 14, 5, 4, 16, 0, 32],
    "TPOW_KEEP_MID": [8, 9, 10, 7, 6, 11, 12, 5, 4, 13, 14, 0, 16, 32],
    "TPOW_KEEP_SIDE": [8, 9, 10, 7, 6, 11, 12, 5, 4, 13, 14, 0, 16, 32],
    "TPOW_BORROW_L1": [14, 13, 15, 0],
    "TPOW_BORROW_L2": [14, 13, 15, 0],
    "TPOW_BORROW_MID": [14, 13, 15, 0],
    "TPOW_BORROW_SIDE": [14, 13, 15, 0],
    "TPOW_GATE_L1": [0, 1, 2, 4, 8, 16, 3, 5, 6, 9, 10, 12, 17, 20, 24, 31],
    "TPOW_GATE_L2": [0, 1, 2, 4, 8, 16, 3, 5, 6, 9, 10, 12, 17, 20, 24, 31],
    "TPOW_GATE_MID": [0, 1, 2, 4, 8, 16, 3, 5, 6, 9, 10, 12, 17, 20, 24, 31],
    "TPOW_GATE_SIDE": [0, 1, 2, 4, 8, 16, 3, 5, 6, 9, 10, 12, 17, 20, 24, 31],
    "TPOW_POLL_L1": [4, 2],
    "TPOW_W2_REFRESH": [0, 1, 8, 2, 4, 15],
    "TPOW_W16_ISSUE": [0, 1, 2, 4, 3, 5, 6, 7],
    "TPOW_EARLY_T": list(range(16)),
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


def stagger_gate_legal(gate: int, stagger: int) -> Tuple[bool, str]:
    """Gate + stagger dependency graph including the L12 warpgroup barrier.

    TPOW_L12_STAGGER makes wg1 block at barrier.sync 4 at the start of stage s
    until wg2 reaches barrier.arrive 4 after its stage-s WGMMA.  wg2 does the
    extra wait_group/release work at odd stages.  A cycle in this graph is a
    deadlock and is pruned before any compile.
    """
    if not (0 <= gate <= 31):
        return False, "gate mask out of range 0..31"
    if not (0 <= stagger <= 15):
        return False, "stagger stage out of range 0..15"
    edges: Dict[Tuple[int, int, str], List[Tuple[int, int, str]]] = {}

    def edge(a: Tuple[int, int, str], b: Tuple[int, int, str]) -> None:
        edges.setdefault(a, []).append(b)

    for wg in range(3):
        for t in range(16):
            edge((wg, t, "s"), (wg, t, "m"))      # wait_ready + gates + stagger wait
            edge((wg, t, "m"), (wg, t, "e"))      # 8 WGMMA + commit (+ wg2 wait)
            if t + 1 < 16:
                edge((wg, t, "e"), (wg, t + 1, "s"))
    # Gate waits happen before the stage's WGMMA; gate opens after it.
    if gate & 2:
        edge((2, 0, "e"), (1, 0, "s"))
    if gate & 4:
        edge((1, 0, "e"), (0, 0, "s"))
    if gate & 8:
        edge((0, 0, "e"), (2, 1, "s"))
    if gate & 16:
        edge((2, 1, "e"), (1, 1, "s"))
    # Stagger: wg2's arrive is after its WGMMA; wg1's sync blocks its WGMMA.
    edge((2, stagger, "e"), (1, stagger, "s"))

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
            return False, f"gate/stagger cycle at {n}"
    return True, "ok"


# Descriptor arithmetic (16-byte units) for the two K-panels x four WGMMA of
# one L12 stage.  These values mirror wire::mma_step and kPanelBytes = 57344.
PANEL_UNITS = 57344 // 16
DESC_START_STEPS = [(2, 512), (254, 512), (2, 512)]  # j=1,2,3 within a panel
DESC_PANEL_STEP = (3326, 2048)                        # i=0,j=3 -> i=1,j=0


def direct_descriptor_offsets(start_slab: int) -> List[Tuple[int, int]]:
    out: List[Tuple[int, int]] = []
    for i in range(2):
        slab = start_slab + i * PANEL_UNITS
        for j in range(4):
            out.append((slab + (j // 2) * 256 + (j % 2) * 2,
                        slab + j * 512))
    return out


def descriptor_chain(mode: int, start_slab: int = 0) -> List[Tuple[int, int]]:
    """Return the (da, db) start-word offsets presented to each of 8 WGMMAs.

    mode 0: direct descriptor arithmetic (no advance_ss dependency chain)
    mode 1: advance_ss before each MMA (solver default)
    mode 2: advance_ss after each MMA (same values, different live range)
    """
    if mode == 0:
        return direct_descriptor_offsets(start_slab)
    da = db = start_slab
    out: List[Tuple[int, int]] = []
    if mode == 1:
        for i in range(2):
            for j in range(4):
                if i == 1 and j == 0:
                    da += DESC_PANEL_STEP[0]
                    db += DESC_PANEL_STEP[1]
                elif j == 2:
                    da += 254
                    db += 512
                elif j != 0:
                    da += 2
                    db += 512
                out.append((da, db))
        return out
    if mode == 2:
        for i in range(2):
            for j in range(4):
                out.append((da, db))
                if i == 0 and j < 3:
                    da += DESC_START_STEPS[j][0]
                    db += DESC_START_STEPS[j][1]
                elif i == 0 and j == 3:
                    da += DESC_PANEL_STEP[0]
                    db += DESC_PANEL_STEP[1]
                elif i == 1 and j < 3:
                    da += DESC_START_STEPS[j][0]
                    db += DESC_START_STEPS[j][1]
        return out
    raise ValueError(f"unknown descriptor update mode {mode}")


def descriptor_legal(mode: int) -> Tuple[bool, str]:
    if mode not in (0, 1, 2):
        return False, f"descriptor update mode {mode} not in {{0,1,2}}"
    for start in (0, 7, 16, PANEL_UNITS, 3 * PANEL_UNITS + 11):
        want = direct_descriptor_offsets(start)
        got = descriptor_chain(mode, start)
        if got != want:
            for k, (g, w) in enumerate(zip(got, want)):
                if g != w:
                    return False, (f"descriptor mode {mode} start={start} mma {k}: "
                                   f"got {g}, expected {w}")
    return True, "ok"


# ---------------------------------------------------------------------------
# Epilogue live-range and latency model (own_epilogue own_parts)
# ---------------------------------------------------------------------------

ROLE_TURN_KEYS = (
    ("TPOW_TURN_L1", "TPOW_KEEP_L1"),
    ("TPOW_TURN_L2", "TPOW_KEEP_L2"),
    ("TPOW_TURN_MID", "TPOW_KEEP_MID"),
    ("TPOW_TURN_SIDE", "TPOW_KEEP_SIDE"),
)
# Register model: c[128] is live from the WGMMA loop through its A part, next
# groups are born at Z, packed z halves at A and freed at S, bias pairs at L
# (or prefetched before the epilogue).  Base 6 covers loop/address/policy
# registers held across the epilogue.  Baseline KEEP=11 => 158 registers,
# matching the measured 158-160.
LIVE_BASE_REGS = 6
TURN_LATENCY = {"A": 16, "S": 3, "L": 3, "Z": 16, "B": 1, "W": 0}


def epilogue_model(turn: str, bias_pairs: int, early_t: int = 15,
                   bias_persist: bool = True) -> Tuple[bool, Dict[str, object]]:
    """Simulate own_epilogue live ranges and latency for one role."""
    ok, why = turn_legal(turn, bias_pairs)
    if not ok:
        return False, {"error": why}
    parts = split_turn(turn)
    live_c = [True] * 8          # 16 regs each
    live_next = [False] * 8      # 16 regs each, born at Z
    z_regs = [0] * 8             # 4 regs per packed z slot, filled 2+2 by A pair
    bias_live = [j < bias_pairs for j in range(32)]  # 2 regs each
    prefetched = 2 * bias_pairs
    y_pre = 2 if early_t <= 15 else 0

    def live_regs() -> int:
        n = LIVE_BASE_REGS + y_pre
        n += 16 * sum(live_c) + 16 * sum(live_next)
        n += sum(z_regs)
        n += 2 * sum(bias_live)
        return n

    peak = live_regs()
    area = 0
    cycles = 0
    w_pos = -1
    first_store = -1
    for idx, part in enumerate(parts):
        op, xc = part[0], part[1]
        x = int(xc) if xc.isdigit() else 0
        cycles += TURN_LATENCY.get(op, 1)
        if op == "L":
            for j in range(4 * x, 4 * x + 4):
                if j >= bias_pairs:
                    bias_live[j] = True
        elif op == "A":
            live_c[x] = False
            for j in range(4 * x, 4 * x + 4):
                bias_live[j] = False
            g = x >> 1
            z_regs[2 * g] += 2
            z_regs[2 * g + 1] += 2
        elif op == "S":
            if first_store < 0:
                first_store = idx
            z_regs[x] = 0
        elif op == "Z":
            live_next[x] = True
        elif op == "W":
            w_pos = idx
        cur = live_regs()
        peak = max(peak, cur)
        area += cur
    return True, {
        "peak_regs": peak,
        "live_area": area,
        "epilogue_cycles": cycles,
        "w_pos": w_pos,
        "parts": len(parts),
        "first_store": first_store,
        "prefetched_bias_regs": prefetched,
        "loop_bias_area": (2 * bias_pairs * 16) if bias_persist else 0,
    }


# ---------------------------------------------------------------------------
# Steady-state L12 WGMMA/TMA dependency and cycle model
# ---------------------------------------------------------------------------

TMA_ISSUE_CYCLES = 3
TMA_LATENCY = 180
WGMMA_ISSUE_CYCLES = 2        # issue cost per WGMMA (8 per stage)
WGMMA_LATENCY = 96            # group completion latency after last issue
COMMIT_CYCLES = 2
BARRIER_CYCLES = 8
BIAS_LOAD_CYCLES = 2


def _stage_work(cfg: Dict[str, object], role: str, t: int) -> Tuple[int, int]:
    """Return (base stage cycles, extra wg2 wait_group cycles) for stage t."""
    commit_groups = int(cfg["TPOW_L12_COMMIT_GROUPS"])
    desc_update = int(cfg["TPOW_L12_DESC_UPDATE"])
    w16 = int(cfg["TPOW_W16_ISSUE"])
    work = TMA_ISSUE_CYCLES + WGMMA_ISSUE_CYCLES * 8 + COMMIT_CYCLES
    # Descriptor arithmetic: direct mode recomputes two descriptors per MMA,
    # advance_ss does one add-pair per update (mode 2 adds a serial dependency
    # after each MMA instead of before).
    if desc_update == 0:
        work += 3 * 8
    elif desc_update == 1:
        work += 2 * 8
    else:
        work += 2 * 8 + 1  # post-update chain extends the stage tail
    if commit_groups == 0:
        work += COMMIT_CYCLES  # second commit
    # TPOW_W16_ISSUE moves issue_step behind WGMMA for selected even stages.
    bit = 0
    if role == "L1":
        bit = 0
    elif role == "L2":
        bit = 2
    elif role == "MID":
        bit = 1
    if bit and (w16 & (1 << bit)) and 4 <= t <= 12 and (t & 1) == 0:
        # TMA issue is deferred behind the 8 WGMMAs; it no longer occupies the
        # stage head but the next stage's ready time slips by the issue cost.
        work += WGMMA_ISSUE_CYCLES * 8
    borrow = int(cfg[f"TPOW_BORROW_{role}"])
    keep = int(cfg[f"TPOW_KEEP_{role}"])
    persist = bool(cfg["TPOW_L12_BIAS_PERSIST"])
    routed_persist = persist and role in ("L1", "L2") and borrow == 0
    if borrow != 0 and t == borrow:
        work += BIAS_LOAD_CYCLES * keep
    elif borrow == 0 and t == 15 and not routed_persist:
        work += BIAS_LOAD_CYCLES * keep
    # wg2 pays wait_group and release_stage at odd stages; the early release
    # waits for the previous stage's WGMMA group to retire.
    extra_wg2 = 0
    if t & 1:
        extra_wg2 = BARRIER_CYCLES
    return work, extra_wg2


def schedule_model(cfg: Dict[str, object], max_live_regs: int = 168) -> Tuple[bool, List[str], Dict[str, object]]:
    """Dependency-constrained evaluation of one L12 configuration."""
    reasons: List[str] = []
    if int(cfg["TPOW_STAGGER_T"]) != 15:
        reasons.append("TPOW_STAGGER_T must be 15 for L34")
    if not (0 <= int(cfg["TPOW_L12_STAGGER"]) <= 15):
        reasons.append("TPOW_L12_STAGGER outside 0..15")
    if int(cfg["TPOW_L12_COMMIT_GROUPS"]) not in (0, 1):
        reasons.append("TPOW_L12_COMMIT_GROUPS not in {0,1}")
    if int(cfg["TPOW_L12_BIAS_PERSIST"]) not in (0, 1):
        reasons.append("TPOW_L12_BIAS_PERSIST not in {0,1}")
    if not (0 <= int(cfg["TPOW_EARLY_T"]) <= 15):
        reasons.append("TPOW_EARLY_T outside 0..15")
    ok, why = descriptor_legal(int(cfg["TPOW_L12_DESC_UPDATE"]))
    if not ok:
        reasons.append(why)
    for role in ("L1", "L2", "MID", "SIDE"):
        ok, why = stagger_gate_legal(int(cfg[f"TPOW_GATE_{role}"]),
                                     int(cfg["TPOW_L12_STAGGER"]))
        if not ok:
            reasons.append(f"TPOW_GATE_{role}/{cfg['TPOW_L12_STAGGER']}: {why}")
    # Bias borrow must be a stage in the solver's legal set and the prefetch
    # must finish before the epilogue uses it.
    for role in ("L1", "L2", "MID", "SIDE"):
        b = int(cfg[f"TPOW_BORROW_{role}"])
        if b not in (0, 13, 14, 15):
            reasons.append(f"TPOW_BORROW_{role}={b} outside {{0,13,14,15}}")
    if reasons:
        return False, reasons, {}

    role_metrics: Dict[str, Dict[str, object]] = {}
    live_peak = 0
    live_area = 0
    epi_cycles = 0
    for turn_key, keep_key in ROLE_TURN_KEYS:
        role = turn_key.rsplit("_", 1)[1]
        turn = str(cfg[turn_key])
        keep = int(cfg[keep_key])
        ok, em = epilogue_model(turn, keep,
                                early_t=int(cfg["TPOW_EARLY_T"]),
                                bias_persist=bool(cfg["TPOW_L12_BIAS_PERSIST"]))
        if not ok:
            reasons.append(f"{turn_key}: {em.get('error', 'illegal epilogue')}")
            continue
        role_metrics[role] = em
        live_peak = max(live_peak, int(em["peak_regs"]))
        # y_pre is formed at TPOW_EARLY_T and stays live through the epilogue.
        y_area = 2 * max(0, 16 - int(cfg["TPOW_EARLY_T"]))
        # Bias prefetch live range inside the steady-state loop: a persistent
        # routed borrow=0 keeps the pairs live across all 16 stages; otherwise
        # the pairs live from the borrow stage to the epilogue.
        borrow = int(cfg[f"TPOW_BORROW_{role}"])
        keep = int(cfg[keep_key])
        if borrow == 0:
            loop_stages = 16 if int(cfg["TPOW_L12_BIAS_PERSIST"]) else 1
        else:
            loop_stages = 16 - borrow
        bias_area = 2 * keep * loop_stages
        live_area += int(em["live_area"]) + bias_area + y_area
        epi_cycles += int(em["epilogue_cycles"])
    if reasons:
        return False, reasons, {}
    if live_peak > max_live_regs:
        reasons.append(f"live range peak {live_peak} > {max_live_regs} registers")
        return False, reasons, {"live_peak_regs": live_peak}

    # Steady-state stage timeline.  Each role has its own TMA ring; the
    # worst-case role sets the iteration time.
    stagger = int(cfg["TPOW_L12_STAGGER"])
    commit_groups = int(cfg["TPOW_L12_COMMIT_GROUPS"])
    groups_per_stage = 1 if commit_groups else 2
    wait_groups = groups_per_stage
    role_cycle: Dict[str, int] = {}
    role_stall: Dict[str, Dict[str, int]] = {}
    for role in ("L1", "L2", "MID", "SIDE"):
        issue_time = [0] * 16
        ready_time = [0] * 16
        stage_start = [0] * 16
        stage_end = [0] * 16
        wg2_end = [0] * 16
        wg1_end = [0] * 16
        mma_done = [0] * 16
        release = [0] * 16
        tma_stall = 0
        ring_stall = 0
        stagger_stall = 0
        gate_stall = 0
        gate = int(cfg[f"TPOW_GATE_{role}"])
        for t in range(16):
            work, extra_wg2 = _stage_work(cfg, role, t)
            # TMA for stage t: pre-loop for t=0; issued at stage t-1 otherwise.
            if t == 0:
                issue_time[t] = 0
            else:
                ring_ready = release[t - 2] if t >= 2 else 0
                issue_time[t] = max(stage_end[t - 1], ring_ready)
                if ring_ready > stage_end[t - 1]:
                    ring_stall += ring_ready - stage_end[t - 1]
            ready_time[t] = issue_time[t] + TMA_LATENCY
            # wg0/wg1/wg2 enter stage t after their previous stage and ready.
            prev = stage_end[t - 1] if t > 0 else 0
            start = max(prev, ready_time[t])
            if ready_time[t] > prev:
                tma_stall += ready_time[t] - prev
            # Gate waits at t=0,1; an open happens at the end of the source
            # stage.  Approximate the intra-warpgroup delay with half a stage
            # when a gate is enabled (exact graph acyclicity is checked above).
            if t == 0 and (gate & 6):
                start += work // 2
                gate_stall += work // 2
            if t == 1 and (gate & 24):
                start += work // 2
                gate_stall += work // 2
            # Stagger: wg1 waits for wg2's end at the same stage.
            if t == stagger:
                wg2_guess = start + work + extra_wg2
                if wg2_guess > start:
                    stagger_stall += wg2_guess - start
                    start = wg2_guess
            stage_start[t] = start
            mma_issue = start + TMA_ISSUE_CYCLES + (WGMMA_ISSUE_CYCLES * 8) // 2
            stage_end[t] = start + work
            wg2_end[t] = stage_end[t] + extra_wg2
            wg1_end[t] = stage_end[t] + (BARRIER_CYCLES if t == stagger else 0)
            # wait_group at odd t retires previous stage's groups; with
            # groups_per_stage == wait_groups this releases stage t-1.
            wait_done = mma_done[t - 1] if t > 0 and (t & 1) else stage_end[t]
            if t > 0 and (t & 1):
                wg2_end[t] = max(wg2_end[t], wait_done + BARRIER_CYCLES)
            mma_done[t] = mma_issue + WGMMA_LATENCY + (groups_per_stage - 1) * 8
            release[t] = max(mma_done[t], wg2_end[t] if (t & 1) else stage_end[t])
        # Epilogue starts after stage 15, overlaps the next tile's stage-0 TMA
        # which was issued at t=15.  W waits for the next ready barrier.
        epi = role_metrics[role]
        epi_cyc = int(epi["epilogue_cycles"])
        w_pos = int(epi["w_pos"])
        turn_key = {"L1": "TPOW_TURN_L1", "L2": "TPOW_TURN_L2",
                    "MID": "TPOW_TURN_MID", "SIDE": "TPOW_TURN_SIDE"}[role]
        parts = split_turn(str(cfg[turn_key]))
        pre_w = sum(TURN_LATENCY.get(p[0], 1) for p in parts[:max(w_pos, 0)])
        next_ready = stage_end[15] + TMA_LATENCY + TMA_ISSUE_CYCLES
        arrive_w = stage_end[15] + pre_w
        wait_cycles = max(0, next_ready - arrive_w)
        total = stage_end[15] + epi_cyc + wait_cycles
        role_cycle[role] = total
        role_stall[role] = {
            "tma_stall": tma_stall,
            "ring_stall": ring_stall,
            "stagger_stall": stagger_stall,
            "gate_stall": gate_stall,
            "wait_cycles": wait_cycles,
        }

    total_cycles = max(role_cycle.values())
    worst_role = max(role_cycle, key=role_cycle.get)
    stall_sum = {k: sum(role_stall[r][k] for r in role_stall)
                 for k in ("tma_stall", "ring_stall", "stagger_stall",
                           "gate_stall", "wait_cycles")}
    # Ranking objective: estimated iteration cycles dominate; live area and
    # peak pressure break ties and encode register-file scheduling cost.
    score = (total_cycles
             + 0.02 * live_area
             + 1.0 * live_peak
             + 0.05 * sum(stall_sum.values()))
    metrics: Dict[str, object] = {
        "total_cycles": total_cycles,
        "worst_role": worst_role,
        "role_cycles": role_cycle,
        "role_stalls": role_stall,
        "stall_sum": stall_sum,
        "live_peak_regs": live_peak,
        "live_area": live_area,
        "epilogue_cycles": epi_cycles,
        "role_epilogue": role_metrics,
        "commit_groups_per_stage": groups_per_stage,
        "wait_groups": wait_groups,
        "descriptor_updates": 8 if int(cfg["TPOW_L12_DESC_UPDATE"]) != 0 else 0,
        "score": score,
    }
    return True, [], metrics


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
    if not (0 <= int(cfg["TPOW_L12_STAGGER"]) <= 15):
        reasons.append("TPOW_L12_STAGGER outside 0..15")
    if int(cfg["TPOW_L12_COMMIT_GROUPS"]) not in (0, 1):
        reasons.append("TPOW_L12_COMMIT_GROUPS not in {0,1}")
    if int(cfg["TPOW_L12_BIAS_PERSIST"]) not in (0, 1):
        reasons.append("TPOW_L12_BIAS_PERSIST not in {0,1}")
    ok, why = descriptor_legal(int(cfg["TPOW_L12_DESC_UPDATE"]))
    if not ok:
        reasons.append(why)
    if not (0 <= int(cfg["TPOW_EARLY_T"]) <= 15):
        reasons.append("TPOW_EARLY_T outside 0..15")
    for role in ("L1", "L2", "MID", "SIDE"):
        ok, why = stagger_gate_legal(int(cfg[f"TPOW_GATE_{role}"]),
                                     int(cfg["TPOW_L12_STAGGER"]))
        if not ok:
            reasons.append(f"TPOW_GATE_{role}/{cfg['TPOW_L12_STAGGER']}: {why}")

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
# Dependency-constrained legal-space exploration, scalable ranking, shortlist
# ---------------------------------------------------------------------------

KEEP_AXIS = [11, 10, 12, 9, 8, 7, 6, 13, 5, 4, 14, 0, 1, 2, 3, 15, 16, 32]
KEEP_WEIGHTS = [14, 12, 10, 9, 9, 7, 6, 5, 4, 3, 3, 1, 1, 1, 1, 2, 2, 1]
BORROW_AXIS = [14, 13, 15, 0]
BORROW_WEIGHTS = [10, 4, 3, 3]
GATE_AXIS = [0, 1, 2, 4, 8, 16, 3, 5, 6, 9, 10, 12, 17, 20, 24, 31,
             7, 11, 13, 14, 15, 18, 19, 21, 22, 23, 25, 26, 27, 28, 29, 30]
MUTABLE_AXES = [
    "TPOW_L12_STAGGER", "TPOW_L12_COMMIT_GROUPS", "TPOW_L12_BIAS_PERSIST",
    "TPOW_L12_DESC_UPDATE", "TPOW_KEEP_L1", "TPOW_KEEP_L2",
    "TPOW_KEEP_MID", "TPOW_KEEP_SIDE", "TPOW_BORROW_L1", "TPOW_BORROW_L2",
    "TPOW_BORROW_MID", "TPOW_BORROW_SIDE", "TPOW_GATE_L1", "TPOW_GATE_L2",
    "TPOW_GATE_MID", "TPOW_GATE_SIDE", "TPOW_POLL_L1", "TPOW_W2_REFRESH",
    "TPOW_W16_ISSUE", "TPOW_EARLY_T", "TPOW_TURN_L1", "TPOW_TURN_L2",
    "TPOW_TURN_MID", "TPOW_TURN_SIDE",
]
_TURN_POOL_CACHE: Dict[Tuple[int, int], List[str]] = {}


def random_legal_turn(rng: random.Random, bias_pairs: int,
                      w_early_prob: float = 0.15) -> str:
    """Random topological order of own_epilogue parts legal for bias_pairs.

    Dependencies mirror own_complete: L x before A x when group x has a
    non-prefetched pair, A(x&~1)/A(x|1) before S x, A x before Z x.
    """
    nodes: List[Tuple[str, int]] = []
    deps: Dict[Tuple[str, int], List[Tuple[str, int]]] = {}
    for x in range(8):
        if 4 * x + 3 >= bias_pairs:
            nodes.append(("L", x))
            deps[("L", x)] = []
    for x in range(8):
        nodes.append(("A", x))
        deps[("A", x)] = [("L", x)] if 4 * x + 3 >= bias_pairs else []
    for x in range(8):
        nodes.append(("S", x))
        deps[("S", x)] = [("A", x & ~1), ("A", x | 1)]
        nodes.append(("Z", x))
        deps[("Z", x)] = [("A", x)]
    nodes.append(("W", 0))
    deps[("W", 0)] = []
    # A few pauses (B0) add instruction-order diversity without data deps.
    for k in range(rng.randint(0, 2)):
        nodes.append(("B", k))
        deps[("B", k)] = []
    prio: Dict[Tuple[str, int], float] = {}
    w_early = rng.random() < w_early_prob
    for n in nodes:
        op = n[0]
        if op == "L":
            base = 0.0
        elif op == "A":
            base = 12.0
        elif op == "S":
            base = 22.0
        elif op == "Z":
            base = 32.0
        elif op == "B":
            base = 45.0
        else:
            base = rng.uniform(0.0, 40.0) if w_early else 70.0
        prio[n] = base + rng.random() * 28.0
    done: set = set()
    out: List[str] = []
    while len(done) < len(nodes):
        ready = [n for n in nodes if n not in done and all(d in done for d in deps[n])]
        if not ready:
            return TURN_L1_DEFAULT
        nxt = min(ready, key=lambda n: (prio[n], n[0], n[1]))
        done.add(nxt)
        out.append(f"{nxt[0]}{nxt[1]}")
    turn = "".join(out)
    return turn if turn_legal(turn, bias_pairs)[0] else TURN_L1_DEFAULT


def turn_pool_for_keep(keep: int, seed: int, size: int = 48) -> List[str]:
    key = (keep, seed)
    if key not in _TURN_POOL_CACHE:
        rng = random.Random(seed * 1009 + keep * 131 + 17)
        pool = [random_legal_turn(rng, keep) for _ in range(size)]
        # Keep the canonical baseline turn when it is legal for this KEEP.
        if turn_legal(TURN_L1_DEFAULT, keep)[0]:
            pool.insert(0, TURN_L1_DEFAULT)
        seen, uniq = set(), []
        for t in pool:
            if t not in seen:
                seen.add(t)
                uniq.append(t)
        _TURN_POOL_CACHE[key] = uniq
    return _TURN_POOL_CACHE[key]


def _pick_weighted(rng: random.Random, vals: Sequence[object],
                   weights: Sequence[int]) -> object:
    return rng.choices(list(vals), weights=list(weights), k=1)[0]


def sample_config(rng: random.Random, seed: int, max_live_regs: int) -> Dict[str, object]:
    """Sample one full L12 configuration from the legal-space priors."""
    cfg: Dict[str, object] = dict(DEFAULTS)
    cfg["TPOW_L12_STAGGER"] = 15 if rng.random() < 0.5 else rng.randrange(16)
    cfg["TPOW_L12_COMMIT_GROUPS"] = 1 if rng.random() < 0.7 else 0
    cfg["TPOW_L12_BIAS_PERSIST"] = 1 if rng.random() < 0.7 else 0
    cfg["TPOW_L12_DESC_UPDATE"] = rng.choices([1, 2, 0], weights=[5, 3, 2])[0]
    for role in ("L1", "L2", "MID", "SIDE"):
        keep = int(_pick_weighted(rng, KEEP_AXIS, KEEP_WEIGHTS))
        cfg[f"TPOW_KEEP_{role}"] = keep
        cfg[f"TPOW_BORROW_{role}"] = int(_pick_weighted(rng, BORROW_AXIS, BORROW_WEIGHTS))
        gate = 0 if rng.random() < 0.55 else rng.choice(GATE_AXIS)
        cfg[f"TPOW_GATE_{role}"] = gate
        pool = turn_pool_for_keep(keep, seed)
        cfg[f"TPOW_TURN_{role}"] = rng.choice(pool)
    cfg["TPOW_POLL_L1"] = 4 if rng.random() < 0.7 else 2
    cfg["TPOW_W2_REFRESH"] = 0 if rng.random() < 0.6 else rng.choice([1, 8, 2, 4, 15])
    cfg["TPOW_W16_ISSUE"] = 0 if rng.random() < 0.5 else rng.choice([1, 2, 4, 3, 5, 6, 7])
    cfg["TPOW_EARLY_T"] = 2 if rng.random() < 0.5 else rng.randrange(16)
    return cfg


def mutate_config(rng: random.Random, base_eff: Dict[str, object], seed: int,
                  n_mut: int = 2) -> Dict[str, object]:
    cfg: Dict[str, object] = dict(DEFAULTS)
    cfg.update(base_eff)
    for _ in range(max(1, n_mut)):
        key = rng.choice(MUTABLE_AXES)
        if key.startswith("TPOW_TURN_"):
            role = key.rsplit("_", 1)[1]
            keep = int(cfg[f"TPOW_KEEP_{role}"])
            if rng.random() < 0.5:
                cfg[key] = random_legal_turn(rng, keep)
            else:
                cfg[key] = rng.choice(turn_pool_for_keep(keep, seed))
        elif key.startswith("TPOW_KEEP_"):
            new_keep = int(_pick_weighted(rng, KEEP_AXIS, KEEP_WEIGHTS))
            cfg[key] = new_keep
            role = key.rsplit("_", 1)[1]
            if rng.random() < 0.6:
                cfg[f"TPOW_TURN_{role}"] = rng.choice(turn_pool_for_keep(new_keep, seed))
        elif key.startswith("TPOW_BORROW_"):
            cfg[key] = int(_pick_weighted(rng, BORROW_AXIS, BORROW_WEIGHTS))
        elif key.startswith("TPOW_GATE_"):
            cfg[key] = 0 if rng.random() < 0.4 else rng.choice(GATE_AXIS)
        elif key == "TPOW_L12_STAGGER":
            cfg[key] = 15 if rng.random() < 0.4 else rng.randrange(16)
        elif key == "TPOW_L12_COMMIT_GROUPS":
            cfg[key] = rng.choice([0, 1])
        elif key == "TPOW_L12_BIAS_PERSIST":
            cfg[key] = rng.choice([0, 1])
        elif key == "TPOW_L12_DESC_UPDATE":
            cfg[key] = rng.choice([0, 1, 2])
        elif key == "TPOW_POLL_L1":
            cfg[key] = rng.choice([2, 4])
        elif key == "TPOW_W2_REFRESH":
            cfg[key] = rng.choice([0, 1, 8, 2, 4, 15])
        elif key == "TPOW_W16_ISSUE":
            cfg[key] = rng.choice([0, 1, 2, 4, 3, 5, 6, 7])
        elif key == "TPOW_EARLY_T":
            cfg[key] = rng.randrange(16)
    eff = {k: v for k, v in cfg.items() if str(v) != str(DEFAULTS.get(k))}
    return eff


def rank_tuple(rec: Dict[str, object]) -> Tuple[float, str]:
    return (float(rec["score"]), canonical_defines(rec["defines"]))


def _heap_push(heap: List[Tuple[float, str, int, Dict[str, object]]],
               rec: Dict[str, object], k: int) -> None:
    """Maintain the k best records in O(log k) memory/time (min-heap on -score)."""
    import heapq
    item = (-float(rec["score"]), canonical_defines(rec["defines"]), int(rec["id"]), rec)
    if len(heap) < k:
        heapq.heappush(heap, item)
    elif item[0] > heap[0][0]:
        heapq.heapreplace(heap, item)


def generate_search_candidates(target: int, seed: int, max_live_regs: int,
                               top_k: int = 256,
                               exploit_prob: float = 0.35) -> Tuple[List[Dict[str, object]], List[Dict[str, object]], Dict[str, object]]:
    """Explore the dependency-legal L12 space and return candidates + ranked top-k.

    Uses streaming top-k heap ranking while generating: random global samples
    are mixed with local mutations of the current best candidates.  Every
    accepted candidate has passed variant_legal and schedule_model.
    """
    import heapq
    rng = random.Random(seed)
    candidates: List[Dict[str, object]] = []
    seen: set = set()
    heap: List[Tuple[float, str, int, Dict[str, object]]] = []
    stats: Dict[str, object] = {
        "attempts": 0, "legal": 0, "duplicate": 0,
        "rejected_legality": 0, "rejected_model": 0,
        "rejected_reasons": {},
    }

    def count_reason(reasons: Iterable[str]) -> None:
        rr = stats["rejected_reasons"]
        assert isinstance(rr, dict)
        for r in reasons:
            key = r.split("=")[0].split(":")[0]
            rr[key] = rr.get(key, 0) + 1

    def consider(eff: Dict[str, object], model_only: bool = False) -> Optional[Dict[str, object]]:
        stats["attempts"] = int(stats["attempts"]) + 1
        key = canonical_defines(eff)
        if key in seen:
            stats["duplicate"] = int(stats["duplicate"]) + 1
            return None
        cfg = dict(DEFAULTS)
        cfg.update(eff)
        ok, reasons = variant_legal(cfg)
        if not ok:
            stats["rejected_legality"] = int(stats["rejected_legality"]) + 1
            count_reason(reasons)
            return None
        ok, reasons, metrics = schedule_model(cfg, max_live_regs)
        if not ok:
            stats["rejected_model"] = int(stats["rejected_model"]) + 1
            count_reason(reasons)
            return None
        seen.add(key)
        cid = len(candidates)
        rec: Dict[str, object] = {
            "id": cid,
            "defines": eff,
            "score": round(float(metrics["score"]), 6),
            "metrics": metrics,
        }
        candidates.append(rec)
        stats["legal"] = int(stats["legal"]) + 1
        _heap_push(heap, rec, top_k)
        return rec

    # Always include the baseline first.
    consider({})
    attempts_cap = max(target * 40, 1000)
    while len(candidates) < target and int(stats["attempts"]) < attempts_cap:
        if heap and rng.random() < exploit_prob:
            base = rng.choice(heap)[3]["defines"]
            eff = mutate_config(rng, base, seed, n_mut=rng.choice([1, 1, 2, 2, 3]))
        else:
            cfg = sample_config(rng, seed, max_live_regs)
            eff = {k: v for k, v in cfg.items() if str(v) != str(DEFAULTS.get(k))}
        consider(eff)

    ranked = sorted((item[3] for item in heap), key=rank_tuple)
    return candidates, ranked, stats


def schedule_signature(rec: Dict[str, object]) -> Tuple[object, ...]:
    d = dict(DEFAULTS)
    d.update(rec["defines"])
    def turn_sig(turn: str) -> Tuple[int, int, str]:
        parts = split_turn(turn)
        wpos = next((i for i, p in enumerate(parts) if p.startswith("W")), -1)
        return (wpos, len(parts), turn[:4])
    return (
        d["TPOW_L12_STAGGER"], d["TPOW_L12_COMMIT_GROUPS"],
        d["TPOW_L12_BIAS_PERSIST"], d["TPOW_L12_DESC_UPDATE"],
        d["TPOW_W16_ISSUE"], d["TPOW_POLL_L1"], d["TPOW_W2_REFRESH"],
        d["TPOW_EARLY_T"],
        d["TPOW_KEEP_L1"], d["TPOW_KEEP_L2"], d["TPOW_KEEP_MID"],
        d["TPOW_KEEP_SIDE"], d["TPOW_BORROW_L1"], d["TPOW_GATE_L1"],
        turn_sig(str(d["TPOW_TURN_L1"])), turn_sig(str(d["TPOW_TURN_MID"])),
        rec["metrics"].get("live_peak_regs"),
    )


def select_diverse_shortlist(ranked: List[Dict[str, object]],
                             shortlist: int,
                             seed_chosen: Optional[List[Dict[str, object]]] = None) -> List[Dict[str, object]]:
    """Pick top-ranked variants with structural diversity, baseline first."""
    if not ranked:
        return list(seed_chosen or [])[:shortlist]
    chosen: List[Dict[str, object]] = list(seed_chosen or [])
    # Baseline (id 0) always anchors the shortlist when present.
    baseline = next((r for r in ranked if r["id"] == 0), None)
    if baseline is not None and all(c["id"] != 0 for c in chosen):
        chosen.insert(0, baseline)
    for min_dist in (3, 2, 1):
        for rec in ranked:
            if len(chosen) >= shortlist:
                break
            if any(rec["id"] == c["id"] for c in chosen):
                continue
            sig = schedule_signature(rec)
            if all(sum(1 for a, b in zip(sig, schedule_signature(c)) if a != b) >= min_dist
                   for c in chosen):
                chosen.append(rec)
        if len(chosen) >= shortlist:
            break
    if len(chosen) < shortlist:
        for rec in ranked:
            if len(chosen) >= shortlist:
                break
            if all(rec["id"] != c["id"] for c in chosen):
                chosen.append(rec)
    return chosen[:shortlist]


def cmd_search(args: argparse.Namespace) -> int:
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    target = max(1, args.candidates)
    candidates, ranked, stats = generate_search_candidates(
        target, args.seed, args.max_live_regs, top_k=max(256, args.shortlist * 8),
        exploit_prob=args.exploit_prob)
    # Compile shortlist: baseline + best candidate per live-range bucket, then
    # structurally diverse top-ranked fills.  This keeps low-register backups
    # available when the model's peak estimate is off by a few registers.
    seed: List[Dict[str, object]] = []
    base = next((c for c in candidates if c["id"] == 0), None)
    if base is not None:
        seed.append(base)
    by_peak: Dict[object, Dict[str, object]] = {}
    for rec in candidates:
        peak = rec["metrics"].get("live_peak_regs")
        if peak not in by_peak or rank_tuple(rec) < rank_tuple(by_peak[peak]):
            by_peak[peak] = rec
    for rec in sorted(by_peak.values(), key=rank_tuple):
        if len(seed) >= args.shortlist:
            break
        if all(rec["id"] != c["id"] for c in seed):
            seed.append(rec)
    shortlist = select_diverse_shortlist(ranked, args.shortlist, seed)
    vdir = out_dir / "variants"
    vdir.mkdir(parents=True, exist_ok=True)
    for old in vdir.glob("variant_*.h"):
        old.unlink()

    with (out_dir / "candidates.jsonl").open("w") as f:
        for rec in candidates:
            f.write(json.dumps({
                "id": rec["id"], "defines": rec["defines"],
                "score": rec["score"],
                "live_peak_regs": rec["metrics"].get("live_peak_regs"),
                "live_area": rec["metrics"].get("live_area"),
                "total_cycles": rec["metrics"].get("total_cycles"),
                "worst_role": rec["metrics"].get("worst_role"),
                "stall_sum": rec["metrics"].get("stall_sum"),
            }, sort_keys=True) + "\n")

    variants_out = []
    for i, rec in enumerate(shortlist):
        header = vdir / f"variant_{i:03d}.h"
        note = f"candidate id {rec['id']} score {rec['score']} live_peak {rec['metrics'].get('live_peak_regs')}"
        header.write_text(header_text(rec["defines"], i, note=note))
        variants_out.append({
            "id": i,
            "candidate_id": rec["id"],
            "defines": rec["defines"],
            "score": rec["score"],
            "live_peak_regs": rec["metrics"].get("live_peak_regs"),
            "total_cycles": rec["metrics"].get("total_cycles"),
            "header": f"variants/variant_{i:03d}.h",
        })
    manifest = {
        "tool": "memory/l12_schedule_search.py",
        "command": "search",
        "seed": args.seed,
        "candidates_requested": target,
        "legal_candidates": len(candidates),
        "shortlist_size": len(variants_out),
        "search_stats": stats,
        "max_live_regs": args.max_live_regs,
        "defaults": DEFAULTS,
        "shortlist_ranking": "model score (cycles + live area/peak + stalls), diverse",
        "ranked_top": [
            {"candidate_id": r["id"], "score": r["score"],
             "live_peak_regs": r["metrics"].get("live_peak_regs"),
             "defines": r["defines"]}
            for r in ranked[:min(64, len(ranked))]
        ],
        "variants": variants_out,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(f"searched {stats['attempts']} candidates: {len(candidates)} legal, "
          f"{stats['rejected_legality']} legality-pruned, "
          f"{stats['rejected_model']} model-pruned, {stats['duplicate']} duplicate")
    print(f"wrote {len(variants_out)} shortlist variants to {out_dir} "
          f"(ranked top {min(64, len(ranked))} in manifest)")
    for i, v in enumerate(variants_out[:8]):
        print(f"  short {i}: cand {v['candidate_id']} score={v['score']} "
              f"peak={v['live_peak_regs']} cycles={v['total_cycles']}")
    return 0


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
FUNC_RE = re.compile(r"^\s*Function\s*:\s*(\S+?)\s*$|^\s*Function\s+(\S+?)\s*:\s*$")
RES_RE = re.compile(
    r"^\s*Function\s*:\s*(\S+?)\s*$|^\s*Function\s+(\S+?)\s*:\s*$")
RES_LINE_RE = re.compile(
    r"REG:(\d+)\s+STACK:(\d+)\s+SHARED:(\d+)\s+LOCAL:(\d+)")
SASS_INSN_RE = re.compile(
    r"^\s*/\*[0-9a-fA-F]+\*/\s*(.*?);\s*(?:/\*\s*(0x[0-9a-fA-F]+)\s*\*/)?\s*$")
SASS_ENC_RE = re.compile(r"^\s*/\*\s*(0x[0-9a-fA-F]+)\s*\*/\s*$")


def _func_name(m: re.Match) -> str:
    return (m.group(1) or m.group(2) or "").rstrip(":")


def parse_sass_encoded(text: str) -> Dict[str, List[Dict[str, object]]]:
    """Parse cuobjdump -sass into {function: [{text, enc:[words]}]}.

    Hopper cuobjdump prints one instruction line followed by one or two
    standalone encoding/control-word lines (instruction encoding and control
    bits: stall cycles, yield, reuse, barriers).  Both are retained.
    """
    funcs: Dict[str, List[Dict[str, object]]] = {}
    cur: Optional[str] = None
    for line in text.splitlines():
        m = FUNC_RE.match(line)
        if m:
            cur = _func_name(m)
            funcs.setdefault(cur, [])
            continue
        if cur is None:
            continue
        mi = SASS_INSN_RE.match(line)
        if mi:
            insn: Dict[str, object] = {
                "text": " ".join(mi.group(1).split()),
                "enc": [mi.group(2)] if mi.group(2) else [],
            }
            funcs[cur].append(insn)
        elif funcs[cur]:
            me = SASS_ENC_RE.match(line)
            if me:
                enc = funcs[cur][-1]["enc"]
                assert isinstance(enc, list)
                enc.append(me.group(1))
    return funcs


def parse_sass(text: str) -> Dict[str, List[str]]:
    """Return {function: normalized instruction strings} from cuobjdump -sass."""
    encoded = parse_sass_encoded(text)
    out: Dict[str, List[str]] = {}
    for name, insns in encoded.items():
        out[name] = [str(i["text"]) + ("".join(i["enc"]) if i["enc"] else "") for i in insns]
    return out


def parse_res_usage(text: str) -> Dict[str, Dict[str, int]]:
    """Return {function: {reg,stack,shared,local}} from cuobjdump -res-usage."""
    out: Dict[str, Dict[str, int]] = {}
    cur: Optional[str] = None
    for line in text.splitlines():
        m = RES_RE.match(line)
        if m:
            cur = _func_name(m)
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
    funcs = parse_sass_encoded(cs.stdout)
    l12 = {k: v for k, v in funcs.items() if L12_FUNC_RE.search(k)}
    rec["l12_functions"] = {}
    h_enc = hashlib.sha256()
    h_txt = hashlib.sha256()
    all_encoded = True
    for name in sorted(l12):
        insns = l12[name]
        texts = [str(i["text"]) for i in insns]
        text_hash = sha256_text("\n".join(texts))
        enc_words = ["".join(i["enc"]) for i in insns]
        enc_ok = bool(insns) and all(bool(w) for w in enc_words)
        all_encoded = all_encoded and enc_ok
        enc_hash = sha256_text("\n".join(enc_words)) if enc_ok else None
        rec["l12_functions"][name] = {
            "insns": len(insns),
            "sass_sha256": text_hash,
            "text_sha256": text_hash,
            "encoded_sha256": enc_hash,
            "encoding_present": enc_ok,
            "encoding_words": sum(len(i["enc"]) for i in insns),
        }
        h_txt.update(name.encode() + b"\0" + text_hash.encode() + b"\0")
        h_enc.update(name.encode() + b"\0" + (enc_hash or text_hash).encode() + b"\0")
    rec["l12_text_sha256"] = h_txt.hexdigest()
    rec["l12_encoded_sha256"] = h_enc.hexdigest() if all_encoded else None
    rec["l12_encoding_complete"] = all_encoded
    rec["l12_sass_sha256"] = h_enc.hexdigest() if all_encoded else h_txt.hexdigest()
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
    resource_sig = "|".join(
        f"{name}:REG{r['reg']}:STACK{r['stack']}:SH{r['shared']}:LOC{r['local']}"
        for name, r in sorted(l12_res.items()))
    rec["resource_signature"] = resource_sig
    # Encoded SASS + resource dedup key: identical instruction/control encodings
    # AND identical REG/STACK/SHARED/LOCAL usage.  Falls back to normalized
    # instruction text only when cuobjdump emitted no encoding words.
    encoded_hash = rec.get("l12_encoded_sha256") or rec.get("l12_text_sha256")
    rec["dedup_key"] = f"{encoded_hash}|{resource_sig}"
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

    # Encoded SASS + resource dedup in id order so the baseline (id 0) is the
    # representative.  dedup_mode selects the key.
    seen_hash: Dict[str, int] = {}
    seen_encoded: Dict[str, int] = {}
    for i in ids:
        rec = results[i]
        if rec.get("compiled"):
            if args.dedup_mode == "encoded_resource":
                key = rec.get("dedup_key")
            elif args.dedup_mode == "encoded":
                key = rec.get("l12_encoded_sha256") or rec.get("l12_text_sha256")
            else:
                key = rec.get("l12_text_sha256")
            eh = rec.get("l12_encoded_sha256")
            if eh:
                if eh in seen_encoded:
                    rec["encoded_duplicate_of"] = seen_encoded[eh]
                else:
                    seen_encoded[eh] = i
            if key and key in seen_hash:
                rec["duplicate_of"] = seen_hash[key]
                rec["dedup"] = False
            else:
                if key:
                    seen_hash[key] = i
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
        "dedup_mode": args.dedup_mode,
        "dedup_stats": {
            "encoded_duplicates": sum(1 for i in ids
                                      if results[i].get("encoded_duplicate_of") is not None),
            "resource_encoded_duplicates": sum(1 for i in ids
                                               if results[i].get("duplicate_of") is not None),
        },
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

    # Descriptor update chains: direct, pre-update, post-update all produce
    # the exact same 8 (da, db) descriptor pairs; an unknown mode is rejected.
    for mode in (0, 1, 2):
        ok, why = descriptor_legal(mode)
        check(f"descriptor mode {mode} matches direct arithmetic", ok, why)
    ok, why = descriptor_legal(3)
    check("descriptor mode 3 rejected", not ok, why)
    d1 = descriptor_chain(1, 0)
    check("descriptor chain 8 MMA values", len(d1) == 8, str(len(d1)))
    check("descriptor last MMA offset", d1[-1] == (3842, 5120), str(d1[-1]))
    d2 = descriptor_chain(2, 0)
    check("descriptor post-update equals pre-update", d1 == d2)

    # Commit groups and stagger hooks.
    cfg = dict(DEFAULTS); cfg["TPOW_L12_COMMIT_GROUPS"] = 0
    ok, why, m = schedule_model(cfg, 168)
    check("4-WGMMA commit groups model legal", ok, "; ".join(why))
    check("4-WGMMA commit groups per stage", m.get("commit_groups_per_stage") == 2)
    cfg = dict(DEFAULTS); cfg["TPOW_L12_COMMIT_GROUPS"] = 2
    ok, why = variant_legal(cfg)
    check("commit groups=2 rejected", not ok, "; ".join(why))
    bad_stag = 0
    for g in range(32):
        for st in range(16):
            ok, _ = stagger_gate_legal(g, st)
            if not ok:
                bad_stag += 1
    check("stagger/gate dependency graph acyclic for 512 combos", bad_stag == 0,
          f"{bad_stag} cycles")
    cfg = dict(DEFAULTS); cfg["TPOW_L12_STAGGER"] = 7
    ok, why, m7 = schedule_model(cfg, 168)
    check("L12_STAGGER=7 model legal", ok, "; ".join(why))
    check("L12_STAGGER affects stagger metric",
          m7.get("stall_sum", {}).get("stagger_stall") is not None)

    # Bias and live-range model.
    ok, why, mb = schedule_model(dict(DEFAULTS), 168)
    check("baseline schedule model legal", ok, "; ".join(why))
    check("baseline live peak 158", mb.get("live_peak_regs") == 158,
          str(mb.get("live_peak_regs")))
    cfg = dict(DEFAULTS); cfg["TPOW_KEEP_L1"] = 32
    ok, why, _ = schedule_model(cfg, 168)
    check("KEEP_L1=32 pruned by live range", not ok, "; ".join(why))
    cfg = dict(DEFAULTS); cfg["TPOW_BORROW_L1"] = 0; cfg["TPOW_BORROW_L2"] = 0
    ok, why, mbp = schedule_model(cfg, 168)
    check("persistent borrow=0 model legal", ok, "; ".join(why))
    cfg["TPOW_L12_BIAS_PERSIST"] = 0
    ok, why, mp = schedule_model(cfg, 168)
    check("bias persist=0 model legal", ok, "; ".join(why))
    check("bias persist changes live area",
          mp.get("live_area") != mbp.get("live_area"),
          f"{mp.get('live_area')} vs {mbp.get('live_area')}")
    cfg = dict(DEFAULTS); cfg["TPOW_BORROW_L1"] = 13
    ok, why, mbor = schedule_model(cfg, 168)
    check("borrow stage 13 model legal", ok, "; ".join(why))
    check("borrow stage changes cycles/live area",
          (mbor.get("live_area"), mbor.get("total_cycles")) !=
          (mb.get("live_area"), mb.get("total_cycles")))
    cfg = dict(DEFAULTS); cfg["TPOW_EARLY_T"] = 14
    ok, why, me = schedule_model(cfg, 168)
    check("early destination live range affects live area",
          me.get("live_area") != mb.get("live_area"))

    # Epilogue live-range model and legal topological turn generator.
    ok, em = epilogue_model(TURN_L1_DEFAULT, 11, 2, True)
    check("baseline epilogue live peak 158", ok and em.get("peak_regs") == 158,
          str(em))
    early_w = "W0A0B0L2L3A1B0S0S1Z1A2B0L4A3B0L5S2S3Z0A4B0L6Z2A5B0L7S4S5Z3A6B0Z4A7S6S7Z5Z6Z7"
    ok_e, em_e = epilogue_model(early_w, 11, 2, True)
    check("early W epilogue legal", ok_e, str(em_e))
    check("early W has smaller w_pos than default",
          ok_e and em_e.get("w_pos", -1) < em.get("w_pos", -1))
    for keep in (0, 4, 8, 11, 16, 32):
        rng = random.Random(1234 + keep)
        turns = [random_legal_turn(rng, keep) for _ in range(8)]
        check(f"random legal turns legal for KEEP={keep}",
              all(turn_legal(t, keep)[0] for t in turns),
              str([t for t in turns if not turn_legal(t, keep)[0]]))
    check("legal turns cover different orders",
          len({random_legal_turn(random.Random(7 + i), 8) for i in range(16)}) > 1)

    # Small end-to-end static exploration check.
    cands, ranked, st = generate_search_candidates(64, 99, 168, top_k=32)
    check("small static search reaches target", len(cands) == 64,
          f"{len(cands)} legal from {st['attempts']} attempts")
    check("ranked heap sorted", [rank_tuple(r) for r in ranked] ==
          sorted(rank_tuple(r) for r in ranked))
    check("all generated candidates model-legal",
          all(variant_legal({**DEFAULTS, **c["defines"]})[0] for c in cands))
    check("shortlist diversity selection", len(select_diverse_shortlist(ranked, 8)) == 8)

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

    pf = sub.add_parser("search", help="dependency-constrained exploration + ranked shortlist")
    pf.add_argument("--out", required=True)
    pf.add_argument("--candidates", type=int, default=4096,
                    help="number of dependency-legal candidates to accept")
    pf.add_argument("--shortlist", type=int, default=32,
                    help="number of diverse variants written for compilation")
    pf.add_argument("--seed", type=int, default=20261231)
    pf.add_argument("--max-live-regs", type=int, default=168)
    pf.add_argument("--exploit-prob", type=float, default=0.35,
                    help="fraction of candidates mutated from the current top-k")
    pf.set_defaults(func=cmd_search)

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
    ps.add_argument("--dedup-mode", choices=["encoded_resource", "encoded", "text"],
                    default="encoded_resource",
                    help="SASS dedup key: encoded SASS + resource signature (default), encoded only, or text")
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

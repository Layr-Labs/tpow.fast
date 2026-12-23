# Four trees on the NVL node (r7_bases)

2026-12-22. Remote `W=<cluster>/tpow-swarm/r7_bases`. Local logs: `<local-scratch>/swarm7/bases_work/logs/`.
Measured unless marked [estimate], [inference] or [claim]. NVL = h100-nvl-vm-1. NVL time used: 21.5 of 45 minutes.

## Result

**The four trees tie within about 0.3 TOPS on the node. No rival tree is measurably faster than base5.**

- ba36dfce has the highest mean of the three, +0.16 over base5 as shipped (se 0.11, 6 of 8 rounds). That is below the 2-se limit set in advance. r7_duty then timed the same two binaries for 9 more rounds and got -0.27 (se 0.14). **Together: -0.07 (se 0.10, 17 rounds), a tie.**
- 38fa579a is level with base5. Mixed bundles gain nothing measurable over ba36dfce.
- 8e6fd6d6 is the lowest: -0.23 to base5 as shipped (se 0.09, 0 of 8 rounds). With the lower CPU target the same sign was not resolved (-0.17, se 0.18).
- All three rivals are exact in every test and I found nothing that makes them unsafe to submit. Their CPU use is 1.980-1.984 cores here: above our 1.98 gate, below the hard limit of 2.0.
- **The node does not test the rivals' host path.** The CPU computes only about 1,100 of 4,194,304 units here. Any gain from that path on the ranked host is invisible in these numbers.

## Timing

`nvl4.py`: soaked at 67-69 C, palindromic order rotated each round, two runs per build per round, 8 rounds per job. All output hashes agree within every round. Rule written before timing: `W/RULE.txt`.

### Tree minus base5

| Tree | A: as shipped (job 14604) | B: CPU target lowered to 1.965 (job 14634) | A and B together, 16 rounds* |
|---|---|---|---|
| ba36dfce | **+0.16**, se 0.11, 6/8 | +0.08, se 0.16, 5/8 | +0.12, se 0.09, 11/16 |
| 38fa579a | **-0.00**, se 0.07, 5/8 | -0.16, se 0.23, 4/8 | -0.08, se 0.12, 9/16 |
| 8e6fd6d6 | **-0.23**, se 0.09, 0/8 | -0.17, se 0.18, 2/8 | -0.20, se 0.10, 2/16 |

*Not in the written rule, which pools only identical binaries. The GPU source is the same in A and B; only the CPU target differs.

Per round, TOPS:

| Job | Tree | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| A | ba36dfce | -0.10 | +0.04 | -0.25 | +0.24 | +0.66 | +0.03 | +0.09 | +0.59 |
| A | 38fa579a | +0.29 | +0.04 | +0.04 | -0.08 | -0.29 | +0.11 | +0.10 | -0.24 |
| A | 8e6fd6d6 | -0.24 | -0.00 | -0.07 | -0.71 | -0.05 | -0.40 | -0.06 | -0.31 |
| B | ba36dfce | +0.64 | -0.83 | +0.09 | -0.08 | -0.04 | +0.29 | +0.16 | +0.44 |
| B | 38fa579a | -0.14 | -1.07 | +0.96 | -0.68 | -0.67 | +0.05 | +0.23 | +0.07 |
| B | 8e6fd6d6 | -0.51 | -0.91 | -0.11 | -0.12 | -0.17 | +0.31 | -0.52 | +0.70 |

### Clock, power, CPU

| Job | Build | TOPS | MHz | W | CPU cores, mean / max |
|---|---|---:|---:|---:|---|
| A | base5 | 1,294.44 | 1,324.3 | 394.13 | 1.960 / 1.961 |
| A | ba36dfce | 1,294.60 | 1,326.4 | 394.11 | 1.982 / **1.984** |
| A | 38fa579a | 1,294.44 | 1,327.0 | 393.99 | 1.982 / **1.984** |
| A | 8e6fd6d6 | 1,294.21 | 1,327.2 | 394.14 | 1.982 / **1.983** |
| B | base5 | 1,293.89 | 1,323.1 | 394.08 | 1.959 / 1.961 |
| B | ba36dfce, 1.965 | 1,293.98 | 1,324.9 | 394.17 | 1.959 / 1.961 |
| B | 38fa579a, 1.965 | 1,293.74 | 1,324.9 | 394.10 | 1.959 / 1.961 |
| B | 8e6fd6d6, 1.965 | 1,293.73 | 1,325.3 | 394.15 | 1.959 / 1.961 |

**The rivals run about 2 to 3 MHz faster at the same power and do 0.13 to 0.24 % less work per MHz.** So they use less energy per cycle but lose some duty, and the two cancel. base5's own atomics move is a duty gain and none of the rivals has it.

### Extra rounds from r7_duty

Read from its logs; I did not verify its merged build. `ba` is a link to my ba36dfce binary and base5 is the same final_vnni. `bad` is ba36dfce plus base5's atomics move.

| Contrast | Job | Rounds | Mean | se | Positive |
|---|---|---:|---:|---:|---:|
| ba36dfce - base5 | 14657 | 9 | -0.27 | 0.14 | 2/9 |
| ba36dfce - base5, with my job A | 14604 + 14657 | 17 | **-0.07** | 0.10 | 8/17 |
| `bad` - ba36dfce | 14606 | 12 | +0.32 | 0.12 | 10/12 |
| `bad` - ba36dfce | 14657 | 9 | +0.33 | 0.13 | 7/9 |
| `bad` - base5 | 14657 | 9 | +0.06 | 0.15 | 6/9 |

So the atomics move helps ba36dfce by about 0.3, but the direct comparison does not show the merged tree above base5.

### Rivals against each other

r7_merge timed the same three source files (checksums match) in its own builds, 16 rounds, jobs 14605 and 14614.

| Contrast | Mine, A (8) | Mine, B (8) | r7_merge (16) | All 32 |
|---|---|---|---|---|
| 38fa579a - ba36dfce | -0.17, se 0.18 | -0.24, se 0.19 | +0.08, se 0.12 | -0.06, se 0.09 |
| 8e6fd6d6 - ba36dfce | -0.39, se 0.15 | -0.25, se 0.16 | +0.01, se 0.11 | -0.15, se 0.08 |

8e6fd6d6's deficit in job A did not repeat in r7_merge's rounds. Treat it as "not better", not as a proven loss.

### Host share (job 14623)

Copies of the four trees with two debug prints, two runs each way per tree.

| Host | Tree | Units done by the CPU | Last GPU bundle | Wait in `host.finish()` |
|---|---|---:|---:|---|
| NVL node | base5 | 1,152 | 11,392 units | 0.7-2.1 ms |
| NVL node | the three rivals | 1,080 | 11,464 units | 0.15-0.6 ms |
| SXM node, job 14644 | base5, ba36dfce, 38fa579a | 4,479-4,626 | about 8,000 units | under 0.4 ms |

- 1,100 units are worth about 0.35 TOPS. The new host path does not do more work than base5's here.
- Does the GPU wait for the host? Not visibly. The join runs while the GPU still has queued work: L3 and L4 of the five-grid bundle in base5, its digest kernel in the rivals [code reading; 0.7 ms for that kernel is their claim]. I did not trace it.
- The last GPU bundle is a partial grid of about 11,400 units on this node, so mixed bundles were exercised in every run and still showed no gain. On a host that finishes close to 12,544 units there would be no partial grid left, and 38fa579a would behave like ba36dfce [inference].

## Gates

| Check | ba36dfce | 38fa579a | 8e6fd6d6 |
|---|---|---|---|
| gate.py, pure and vnni | PASS, errors 0 | PASS, errors 0 | PASS, errors 0 |
| Spills / stack / C75x / max registers | 0 / 0 / 0 / 167 | 0 / 0 / 0 / 167 | 0 / 0 / 0 / 167 |
| Sandboxed ranked build, host test | rc 0, OK | rc 0, OK | rc 0, OK |
| Build job | 14570 | 14571 | 14572 |
| verify_exact_ext (pure, vnni, ranked), SXM | 12/12 each | 12/12 each | 12/12 each |
| Full 2^22 twice per build, SXM | 0 mismatches | 0 mismatches | 0 mismatches |
| Exactness job | 14586 | 14588 | 14590 |
| Edge sizes (pure, vnni, ranked), SXM | 104 sizes, 0 mismatches | 104 sizes, 0 mismatches | 104 sizes, 0 mismatches |
| Edge job | 14587 | 14589 | 14591 |
| GPU memory, NVL | 54,821 MiB | 54,821 MiB | 54,821 MiB |

- The job B builds passed gate.py, 12/12 and 2^22 twice (jobs 14592-14594, 14633). They did not get the edge sizes.
- base5 also passes the 104 sizes, pure and ranked builds (job 14585). Its memory is 54,773 MiB, 48 MiB less.
- The last ranked-build edge runs ended two minutes after job A started. The timed vnni builds had already passed all sizes.
- **Edge sizes** (`W/edge2.py`): the 42 of final5 plus 62 more. 38fa579a needs at least 34 visits of 48 units, so its path starts at 1,585 units (33 visits end at 1,584), not 1,632. The list covers both, one grid, 64 and 65 grids, and those steps after one and two full bundles. Sizes run in shuffled order, because the partial-sum clear carries over to the next call, and the small ones again in ascending order.

Registers, vnni builds (base5 from its own report):

| Kernel | base5 | ba36dfce | 38fa579a | 8e6fd6d6 |
|---|---|---|---|---|
| l12 front <4,4> / <4,2> / side | 160 / 156 / 162 | 160 / 156 / 162 | 160 / 156 / 162 | 160 / 156 / 162 |
| l12 <4,4> / <4,2> / <1,2> | 159 / 157 / 158 | 159 / 157 / 158 | 159 / 157 / 158 | 159 / 157 / 158 |
| l34 <4,4> / <4,2> / <1,2> | 163 / 154 / 161 | **167** / 154 / 160 | **167** / 154 / 161 | **167** / 154 / 161 |
| embed / embed_panel_v4 | 166 / 162 | 166 / 162 | 166 / 162 | 166 / 162 |

tpow_init and CPU on NVL (job 14702: three fresh processes per build, one 2^22 run each):

| Tree | Ranked build: init, s | CPU cores | Vnni build: init, s | CPU cores |
|---|---|---:|---|---:|
| base5 | 0.52-0.53 | 1.596 | 0.74-0.75 | 1.958 |
| ba36dfce | 0.53-0.60 | 1.610 | 0.81-0.82 | 1.983 |
| 38fa579a | 0.53-0.60 | 1.610 | 0.81-0.82 | 1.984 |
| 8e6fd6d6 | 0.53-0.58 | 1.610 | 0.81-0.82 | 1.983 |

The ranked build takes the AMX path on this node, so its CPU use here says little about the ranked host. The TOPS in that log are single unsoaked runs; do not rank with them. The slowest init on any machine was 4.05 s (8e6fd6d6 vnni, once, on the busy SXM node).

## Safety for submission

| Risk | Finding |
|---|---|
| CPU above 2.0 cores | Never. Highest single run 1.984. Margin 0.016 cores; base5 has 0.039 |
| Init near 30 s | No. At most 0.82 s on NVL, 4.05 s once on the loaded SXM node |
| GPU memory | +48 MiB over base5 |
| Edge size failures | None |
| Registers | L34 Main has 1 register of headroom under our 168 gate |

Lowering the CPU target to 1.965 (`-DTPOW_VNNI_TARGET_MILLI=1965`) gives 1.961 cores. On this node that costs nothing measurable, but the node cannot say what it costs on the ranked host.

## The W3/W4 contradiction

Not resolved here. Our port of W3/W4 placement onto base5 lost 0.72; ba36dfce ships placement of W1 to W4 and ties base5. ba36dfce also changes the X copies, the weight ordering and the head reset, so a tie between whole trees does not isolate the placement. It does show that placement and a competitive result can coexist.

## Limits

- 8 rounds per job. Differences under about 0.2 TOPS are not resolved.
- The two ba36dfce - base5 jobs differ by 0.43 (+0.16 and -0.27), about 2.4 times their combined se. Single 8-round jobs are less certain than their se suggests.
- Ranked builds were not timed against each other.
- The node's CPU, page layout and temperature differ from the ranked host.

## Recommendation

- **Do not switch to a rival tree as it is.** On this node none beats base5 by a resolved margin.
- ba36dfce plus the atomics move is better than ba36dfce by about 0.3, but not shown to be better than base5 here (+0.06, se 0.15). Its case rests on the ranked host, where the rivals' host path may count for more [inference].
- Leave out mixed bundles and side 2x1: no gain measured for either.

## Files

Sources `W/src/{base5,ba36dfce,38fa579a,8e6fd6d6}`, binaries `W/bin/<tree>_{pure,vnni,bwrap}` and `W/bin/{ba36,38fa,8e6f}_c_vnni`, debug trees `W/dbg/`. tpow_solver.cu md5: base5 634897a65a5d10037e747dc9e307a7de, ba36dfce 7b6cf7045d246965337ba4cd829325af, 38fa579a 0fd2c9d27a7ca47cd2d54f4339577942, 8e6fd6d6 31d38b90966e91f20d45bd4f13b2c277. Pooling script: `bases_work/pool.py`. No patch was produced.

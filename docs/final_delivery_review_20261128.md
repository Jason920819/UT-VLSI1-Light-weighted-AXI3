# Final profile 7 merge-review handoff — November 28, 2026

All four RTL suites, routed zero-delay gate suites, and implementation checks below were executed afresh on LRC at the pinned verification commit. The numerical collector passed. This supports review of the bounded functional contract and the stated single-corner physical comparison. It does not establish SDF timing-simulation signoff, formal correctness, or a universal performance improvement. No merge has been performed.

## 1. Version and delivery state

- PR: https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/pull/10
- Base: `validation/final-profile7`; head: `validation/final-profile7-audit`.
- Actual tested verification/optimized-source commit: `3a90aea52bf7bd52c296196f7f0b350dada4011f`. Baseline RTL source is the separate resolved baseline commit below.
- Subsequent delivery changes contain documentation and authored results only. RTL, testbench, scripts and flow are identical to the tested commit; their diff must remain empty. The delivery commit is the PR head and cannot embed its own SHA. `git status --porcelain` must be empty after importing the published commit.
- Dependency chain: #10 → #9 → #8 → #6 → main. Review the entire chain before merging into main. Optional four-beat PR #7 is excluded.
- Explicit final build: `bash scripts/build_profile7.sh /tmp/axi3-profile7-review-build` selects `+define+AXI3_ARCH_PROFILE=7`. The generic package default remains profile 0, so a generic build without the define is not the final profile 7 build. This explicit build was actually compiled successfully.
- Successful bursts remain one/two-beat INCR. No four-beat feature was added. Main and the baseline tag were not moved.

## 2. Four independently compiled variants and contracts

| Variant | RTL source commit | Compile define | Capacity / release |
|---|---|---|---|
| baseline | 327a5736187d0206e9cf7e5b874063c2ce95fd91 | AXI3_ARCH_PROFILE=0 | One total outstanding per master; ownership until upstream response handshake |
| p0 | 3a90aea52bf7bd52c296196f7f0b350dada4011f | AXI3_ARCH_PROFILE=0 | One total outstanding per master; ownership until upstream response handshake |
| p3 | 3a90aea52bf7bd52c296196f7f0b350dada4011f | AXI3_ARCH_PROFILE=3 | One total per master; EARLY downstream release |
| p7 | 3a90aea52bf7bd52c296196f7f0b350dada4011f | AXI3_ARCH_PROFILE=7 | One read plus one write per master; EARLY downstream release |

The original baseline is tag `baseline-v1.0.0`, annotated object `5c3bb817f1cb8d8251c31f71646adfd9b915c39e`, resolved commit `327a5736187d0206e9cf7e5b874063c2ce95fd91`. The tag currently resolves there; older historical local tag objects were preserved, not retagged. The baseline define is ignored by its original RTL. A/profile 0 includes the earlier address-legality optimization and is not the original baseline. Profile 3 enables FAST+EARLY; profile 7 enables FAST+EARLY+SPLIT.

All variants have two masters/two slaves, 32-bit address, 128-bit data, 16 byte strobes, four local IDs (two ID bits, three extended bits). Each direction is ordered with at most one admitted transaction per applicable lane; this is not arbitrary AXI3 multiple-ID reordering. Write addressing precedes write data. For dependent same-address readback, ARVALID is issued only after the preceding B handshake. Independent concurrent read/write streams use disjoint addresses; no new same-address cross-direction ordering guarantee is claimed. Reset is coordinated synchronous active-low reset and explicitly aborts accepted in-flight transactions.

Source, workload, runner, generated harness, library, flow, configuration, netlist and schedule SHA-256 values are in `../results/final_validation/run_2026-11-28/hash_manifest.json`. The common physical configuration hash is `1dbb52bc2032a10a6331cd61a11e49265717b19eb1efbd63f369a2e538bc46a0`. Actual workload intent hashes are also recorded per workload in `comparison.json` and checked equal across all four variants.

## 3. Supplementary tests, applicability and evidence

Evidence paths below are relative to `runs/` inside the durable LRC archive described in section 7. Substitute V=`baseline,p0,p3,p7` and each listed SEED. Each applicable test passed both RTL and routed zero-delay gate simulation unless specified otherwise. Exact negative assertions are RTL-only.

| Test / check | Applicability and result | Evidence |
|---|---|---|
| final dependent matrix | All four: 672/672 bins; B handshake before same-address AR; masked expected memory checked | rtl/V/final_seed_SEED.log; gate/V/final_seed_SEED.log; tb/final/tasks.svh |
| final_hold + audit_early_reset | All four response stability checks PASS; proven same-slave downstream ownership reuse while old response held/reset: p3/p7, 8/8 bins | final_seed_SEED.log: held-response and AUDIT_EARLY_RESET markers |
| final_boundary + tb_arch_controls | All four pending-address/final-response boundaries; p3/p7 direct ownership handoff 8 cases; p0 idle-gap contract 8 cases | rtl/V/tb_axi_controls.log; final_seed_SEED.log boundary events |
| final_opposite + final_capacity | p7 independent R/W PASS; same-direction second request blocked. Others must serialize and are checked accordingly | final_seed_SEED.log; opposite_direction and same_direction_capacity matrices |
| audit_error_hold | All four 8/8 bins: hold DECERR write or SLVERR read response 40 cycles; opposite finishes only for p7 before release | final_seed_SEED.log: AUDIT_ERROR_HOLD |
| final_reset_case + audit_pending_reset | Six common in-flight phases; seventh simultaneous R/W phase p7; cancelled unaccepted next offers separately counted | final_seed_SEED.log: reset phase and AUDIT_PENDING_RESET / FINAL_LANE_COUNTS |
| bounded independent-channel stress | Ten seeds, 320 accepted/completed stress transactions per seed; 512-cycle conditional progress bound PASS | final_seed_SEED.log; coverage.bounded_progress |
| audit_unbounded_endpoint | All four: 600-cycle permanently unready endpoint exceeds fairness assumption; other-slave progress PASS; reset accounts accepted abort | final_seed_SEED.log: AUDIT_UNBOUNDED_ENDPOINT |
| fault_WID/WLAST/BID/RID/RLAST/BRESP/RRESP | All four: each expected failure matches its designated original DUT assertion; watchdog/compile/crash not accepted as PASS | rtl/V/fault_NAME.log and rtl/V/summary.json |
| interface/core lockstep, stability, isolation | All four PASS; upstream AW/AR/W stalled-source checks plus existing downstream/response checks retained | tb_axi_isolation.log; seed_SEED.log; final_seed_SEED.log; tb/axi_if_record_harness.sv |

The frozen full randomized suite encodes the original single-total-outstanding and AW-before-AR serialization expectations, so that entire suite is not applied unchanged to SPLIT. It is retained and run for baseline/p0/p3. Profile 7 still runs the unchanged fixed benchmark, seven exact assertion tests and isolation/harness, plus capability-aware architecture/final suites that require independent one-read/one-write admission, same-direction blocking, ordering, stable payloads, reset ledgers and actual simultaneous AW/AR acceptance. Gate negative tests are N/A because synthesis removes DUT assertions; they are not counted as gate PASS.

Per-seed final-directed totals are below (accepted/completed/reset-aborted). They exclude separate legacy tests and benchmark runs. Equality is checked per master/direction, not just globally. Two unaccepted offers are cancelled at reset per seed (one M0 write and one M1 read), separately from accepted aborts. The suite has different applicable reset/admission cases per architecture, so the correctness totals need not match; the seven comparison workloads must and do match.

| Seed | baseline A/C/abort | p0 A/C/abort | p3 A/C/abort | p7 A/C/abort |
|---|---|---|---|---|
| 1 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 7 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 42 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 2026 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 920819 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 314159 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 271828 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 104729 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 65537 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |
| 161803 | 1878/1869/9 | 1878/1869/9 | 1934/1909/25 | 1936/1909/27 |

Full accepted/completed/aborted read/write counts are in `seed_counts.csv`; four lane ledgers for every seed and mode are in `comparison.json`. Completed reads/writes per seed are baseline/p0 935/934, p3/p7 955/954. Positive-suite watchdogs and unexpected assertion/errors: zero. The seven intentional negative failures are accounted separately. Maximum observed bounded stress offer/admission latency: baseline/p0 30/18 cycles, p3 26/17, p7 19/18, all below 512 under the stated bounded endpoints. This finite stress test is not an unbounded fairness proof.

## 4. Coverage and limitations

VCS instrumentation and URG reporting cover the primary RTL DUT only, combining 22 positive samples per variant: ten architecture seeds, ten final-directed seeds and two benchmarks. Duplicate wrapper/DUT, endpoints, frozen executable and negative-failure runs are excluded from this scope. No manual coverage waivers were applied. Raw URG reports are in `rtl/V/coverage/{dashboard,modlist,modinfo}.txt` in the private archive.

| Variant | Line % | Condition % | Toggle % | FSM % | Branch % | Assertion % |
|---|---|---|---|---|---|---|
| baseline | 98.18 | 97.0 | 73.09 | 77.78 | 90.91 | 100.0 |
| p0 | 91.41 | 89.81 | 73.05 | 63.64 | 76.92 | 100.0 |
| p3 | 96.88 | 91.89 | 73.1 | 72.73 | 89.74 | 100.0 |
| p7 | 95.76 | 92.42 | 73.08 | 70.0 | 89.19 | 100.0 |

Assertion coverage 100% is only the tool's measured assertion metric. It is not functional completeness. Different elaborated scopes also prevent treating these code percentages as directly comparable correctness scores.

Functional bin definitions and actual per-bin hit/miss/NA counts for both RTL and gates are in `functional_coverage.json`:

| Matrix definition | Hits / applicable bins | N/A rationale |
|---|---|---|
| Dependent: M2 × S2 × ID4 × length2 × mask21 | 672/672 for each variant; each bin hit ten times | None; masks: 16 single bytes, zero, full, AAAA, 5555, 8001 |
| Held response: M2 × S2 × direction2 × length2 | 16/16 each | None |
| Same-direction capacity: M2 × S2 × direction2 | 8/8 each | None |
| Opposite direction: M2 × S2 × direction2 × same/different slave2 | 16/16 each | Expected serialization for shared profiles; parallel success for SPLIT |
| Capture/completion boundary: slave × direction × ownership target | 4/4 shared, 8/8 EARLY | Same-slave new downstream admission before old upstream completion requires EARLY |
| Reset phases | 6/6 shared, 7/7 p7 | Simultaneous same-master R/W is outside shared capacity contract |
| Held error + opposite normal: M × S × direction | 8/8 each | None |
| Reset after proven EARLY reuse: M × S × direction | 8/8 p3/p7 | Baseline/p0 hold slave ownership until upstream completion; verified serialization instead |
| Reset cancelled next offer: direction | 2/2 each | Unaccepted offer is not accepted-aborted |
| Actual same-edge AW+AR accepts: master | 2/2 p7; M0=145, M1=124 events | Simultaneous admission outside shared capacity contract |
| Stall channel × upstream port | 10/10 each | All five channels on both ports |
| Exact original protocol assertions | 7/7 RTL each | Gate assertion coverage N/A after synthesis |

Uncovered code remains: unused payload/address bit toggles, tracker branches, FSM transitions and configuration-dependent paths (including EARLY bypass of read drain paths). Full tool percentages are retained. These misses are not waived as formally unreachable. Internal-state cross coverage, all possible stall phasings, exhaustive arbitrary concurrent same-address memory semantics, formal proofs, longer bursts and unsupported AXI features are not established. The bounded functional matrix is intentionally finite and is not an exhaustive protocol claim.

## 5. Fair comparison configuration

- Flow: `scripts/run_final_validation.sh`, `scripts/run_architecture.py`, `scripts/run_lrc_implementation.py`, `flow/lrc/{synth,apr}.tcl` (actual flow file paths/hashes are in the manifest). All four builds use the same runner/workload/flow configuration; only source and profile define differ. Baseline source selection includes its own package/interface, including gate-harness compilation.
- Modules: `synopsys/2022`, `cadence/2022`. Executed versions: VCS T-2022.06_Full64; Design Compiler T-2022.03-SP2; Innovus 21.18-s099_1. Assertions are enabled with VCS-specific options; VCS seeds are supplied through its runtime seed option, not Verilator parameters.
- FreePDK45 OSU gscl45 typical 1.1 V / 27 C. Library hashes, not library contents, are published. Common `.lib` SHA-256: `69c0641df1dc737e5c8dbd3950f2daf3b52c6e7767aa081e35e9b0739bf62d6f`; `.db` and `.lef` hashes are in `hash_manifest.json`.
- Implementation clock 6 ns; testbench clock 10 ns. Clock uncertainty 0.05 ns, I/O delays 0.2 ns, output load 0.005 pF, input BUFX2 driver, source clock transition 0.05 ns. Synchronous reset is timed, not false-pathed.
- Utilization 45%, aspect ratio 1, margin 12 um, two tool CPUs, CTS target slew 0.15 ns; M5/M6 power rings, M3 master-left/slave-right pins, M2 clock/reset, top signal routing layer 6. Common placement, CTS, routing and post-route setup/hold/DRV optimization Tcl is unchanged. Timing-driven routing is requested; an internal routing-stage warning says some stage-local automatic timing constraints were ignored, so no claim is made that every internal stage was timing driven. Post-route OCV analysis uses nominal derates and CPPR both.
- No explicit placement/router random seed is set; the same tool defaults are used. No placement-seed sensitivity study was performed. Zero-capacitance library cells AOI21X1, AOI22X1, DFFSR, NAND2X1, NAND3X1, NOR2X1 and TBUFX1 are uniformly excluded by the flow without modifying the library.
- Educational RC uses the basic default capacitance table, LEF resistance and default via resistance (4 ohm), not foundry extraction signoff. No power, Fmax, multi-corner or multi-seed physical claim is made.
- Workload definitions: `tb/final/tasks.svh` and existing pipelined tasks in `tb/architecture/tasks.svh`. The seven common workloads use respectively 24,24,48,48,96,96,96 transactions. Addresses/data/IDs/lengths/masks and per-source ordered AW/AR/W intents are hashed and checked equal. Read/write-only streams are serial; overlap streams are independent; dependent-memory correctness is measured in a separate B-before-read matrix. Address/data recipes and all masks are source-controlled, not inferred from transaction totals.
- Source-delay RNG is stateless and transaction-keyed (seed/master/slave/index/beat/channel), independent for W/B/R. Endpoint availability uses a seed/slave/channel/reset-relative-cycle xorshift calendar with a forced opening every fourth cycle (maximum three blocked cycles); source W gaps ≤3 and B/R holds ≤4. Reset aligns each comparison epoch. First 64 actual calendar decisions are checked offline against the function and across RTL/gates/variants. Equal stimulus intent and availability do not force equal handshake timing.
- Timing starts at the source-controlled cycle counter after workload reset and ends after the workload tasks finish (`cycle-c`, including their common driver overhead). A completion is upstream B handshake or final R handshake. Request latency starts at first sampled asserted AW/AR VALID; accepted-address latency starts at the upstream AW/AR handshake. Cycle differences have no added inclusive +1. Means and nearest-rank p50/p95/p99/max are separately recorded for reads and writes; empty directions have count zero, not a fictitious latency.
- Slot bytes = 16 × (read beats + write beats); effective write bytes = sum popcount(WSTRB); effective aggregate bytes = 16 × read beats + effective write bytes. Throughput divides each by elapsed cycles. The 10 ns simulation period is not a hardware Fmax measurement.

## 6. Actual fresh results and trade-offs

Every row below has identical transactions, beats, useful bytes and intent hash across versions. RTL and routed zero-delay gate metrics/ledgers agree. `workloads.csv` contains all 28 version/workload rows with completed transactions, bytes, cycles and three throughput definitions. `latencies.csv` contains all 112 direction/origin rows with count/mean/max/p50/p95/p99, including explicitly empty directions. `comparison.json` also retains unchanged legacy and nine architecture benchmark results; do not combine those with the new seven workloads into one improvement percentage.

| Workload | Tx | Slot bytes | Useful W bytes | Baseline cycles | p0 | p3 | p7 | p7 vs baseline throughput | p7 vs p0 | p3 vs p0 |
|---|---|---|---|---|---|---|---|---|---|---|
| read_only | 24 | 576 | 0 | 216 | 216 | 216 | 216 | 0.00% | 0.00% | 0.00% |
| write_only | 24 | 576 | 87 | 240 | 240 | 240 | 240 | 0.00% | 0.00% | 0.00% |
| overlap_cross_slave | 48 | 1152 | 87 | 409 | 409 | 362 | 240 | 70.42% | 70.42% | 12.98% |
| overlap_same_slave | 48 | 1152 | 87 | 409 | 409 | 362 | 240 | 70.42% | 70.42% | 12.98% |
| contended_mixed | 96 | 2304 | 174 | 417 | 417 | 369 | 292 | 42.81% | 42.81% | 13.01% |
| pending_next_address | 96 | 3072 | 864 | 465 | 465 | 417 | 340 | 36.76% | 36.76% | 11.51% |
| bounded_response_backpressure | 96 | 2304 | 174 | 492 | 492 | 439 | 329 | 49.54% | 49.54% | 12.07% |

Improvement means `(reference cycles / candidate cycles - 1) × 100%` for matched bytes, not percent reduction in cycles.

| Version | Routed cell area um² | FF | Setup WNS ns | Hold WNS ns | Timing/electrical/DRC/connectivity | Zero-delay gate | SDF timing simulation |
|---|---|---|---|---|---|---|---|
| baseline | 19825.578 | 824 | 0.04 | 0.093 | PASS / PASS / PASS / PASS | PASS | NOT RUN |
| p0 | 17735.316 | 824 | 0.138 | 0.1 | PASS / PASS / PASS / PASS | PASS | NOT RUN |
| p3 | 17790.224 | 826 | 0.203 | 0.075 | PASS / PASS / PASS / PASS | PASS | NOT RUN |
| p7 | 17719.829 | 826 | 0.058 | 0.097 | PASS / PASS / PASS / PASS | PASS | FAIL annotation; simulation not reached |

All four have zero reported max-capacitance/max-transition violating nets, zero reported geometry DRC errors and clean reported connectivity. This is the educational flow's check scope, not foundry signoff. The actual routed netlist hash is matched to each gate run.

Profile 7 area is 10.62% smaller than original baseline but only 0.0873% smaller than A/profile 0; the latter difference is too small to claim robust area superiority from one placement. Profile 3 area is about 0.31% larger than A/profile 0. Both architecture variants add two flip-flops. Profile 7 has less setup margin than p0/p3 (0.058 vs 0.138/0.203 ns). All use the same 6 ns constraint; none is a measured Fmax.

Read-only and write-only workloads show no throughput improvement. Concurrent admitted-address latency can worsen: in `pending_next_address`, p0 read/write accepted-latency mean is 7.000/8.167 cycles, versus p7 10.958/12.938; p7 admits earlier while work remains in flight. Profile 7 pending-write offer latency mean 25.375 is worse than p3 23.667, despite better aggregate throughput. The fixed legacy contended benchmark improves only 344→343 cycles; the other three fixed cases are unchanged. These regressions and unchanged cases must accompany the mixed-workload gains.

## 7. Reproduction, evidence retention and unresolved items

From the PR checkout with its dependencies present, use fresh output directories:

```bash
git checkout validation/final-profile7-audit
git rev-parse HEAD
git diff 3a90aea52bf7bd52c296196f7f0b350dada4011f -- rtl tb scripts flow
git worktree add --detach ../axi3-final-baseline-review 327a5736187d0206e9cf7e5b874063c2ce95fd91
bash scripts/build_profile7.sh /tmp/axi3-profile7-review-build
bash scripts/run_final_validation.sh /tmp/axi3-final-review "$PWD/../axi3-final-baseline-review"
python3 scripts/collect_final_validation.py --runs /tmp/axi3-final-review --output /tmp/axi3-final-review-recollected
```

The wrapper loads the course modules, executes all four RTL/code-coverage suites with seeds 1,7,42,2026,920819,314159,271828,104729,65537,161803, then performs each fresh synthesis/APR and corresponding gate suite. Command lines, return codes, sources, seeds and per-test paths are retained in each summary/log. The explicit build is compile-only; simulation completion is evidenced by the regression runs, not that build alone.

Public authored artifacts in `results/final_validation/run_2026-11-28/`:

- `comparison.json`, `comparison_status.json`: full numeric summary and checked comparisons.
- `workloads.csv`, `latencies.csv`, `seed_counts.csv`, `code_coverage.csv`: complete tabular data.
- `functional_coverage.json`: bin definitions, exact hits/misses, applicability and remaining gaps.
- `hash_manifest.json`, `review_manifest.json`, `SHA256SUMS.json`: source/configuration/schedule identities, provenance and public-file integrity.

Durable local evidence: `/home/ecelrc/students/cc82986/side_project/axi3_final_evidence_20261128/`. Its `private_evidence.tar.gz` has SHA-256 `8794701c7706ab60cc24d360705a8c76c22d299f3cca3ef5b6ba8b2b60921e8e`, contains 675 retained files, and is accompanied by member `SHA256SUMS.json` and `manifest.json`. Archive/member hashes were verified before publication. It retains source snapshots, exact commands/transcripts, code-coverage text, physical reports, routed text products and the SDF failure evidence. No library files, compiled tool databases, licenses or credentials are included. Licensed raw transcripts and routed products are not uploaded to GitHub. The working scratch directory `/tmp/axi3_final_release_20261128` is supplementary and may be cleaned; the archive is the retention copy.

Unresolved/nonzero warnings and limits:

- Optional p7 SDF probe failed strict annotation because VCS reported `SDFCOM_UHICD` (ignored up-hierarchy output interconnect delays). Compile success does not count as annotation/timing-simulation success. No timed run completed; other three SDF probes were not run. Evidence: `runs/sdf_probe/` in the private archive. If merge acceptance requires SDF timing simulation, this is an open blocking requirement.
- DC ELAB-311/UID-401: enumerated-case default pruning and reset driver attributes. Innovus reports library/PG-pin mismatches (IMPVL-159), missing via/sheet/foundry extraction data and default RC fallbacks (IMPEXT-2773/2766/2882/6197/3518/3032), skipped `set_units` (TCLCMD-1461), floorplan adjustment (IMPFP-325), absent scan chain (IMPSP-9025), analysis-mode change (IMPOPT-3195), excluded clock-cell families/no full-cycle gate cells (IMPCCOPT-4325/1182), obsolete options (IMPTCM-77/NRIF-91/IMPPSP-1003), routing-stage timing constraint limitations/congestion grid/reroute notices (NRIG-100/1303, NRGR-22), glitch report/transition accuracy/extraction reset/SDF handling notices (IMPOPT-7320, IMPESI-3140, IMPEXT-3493, SDF-808) and suppressed repeated-message notices (EMS-27). Raw counts/messages remain in `runs/ppa/V/{synth,apr}/` logs. These are not represented as zero warnings.
- Timing diagnostics retain ideal source-clock/no-drive messages for external clock inputs; CTS leaf latencies are nonzero. Educational RC, one typical corner and default placement seed limit physical conclusions. No scan, power, formal proof, exhaustive stall/state coverage or place-seed sweep was performed.
- This November 28 pinned-commit run supersedes the preliminary same-day scratch checks only. November 24 results in `run_2026-11-24` and earlier architecture/implementation reports remain historical and were not overwritten. Similar PPA numbers are freshly reproduced because RTL/flow are unchanged; they are not copied measurements.
- No unresolved unexpected positive functional failure remains in the reported scope. Reviewers must still decide whether the stated capacity/order contract, incomplete code coverage and missing SDF timing simulation meet their merge policy. The PR has not been merged.

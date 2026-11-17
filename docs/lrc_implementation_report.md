# Lightweight AXI3 interconnect: LRC implementation and experiments

Team: Geng-Yi Lee, Chia-Sung Chang, Andrade Alan, Greyson Windham.
Measured on LRC, November 17, 2026.

## Result and scope

Three independent RTL optimizations and one combination were implemented and
tested. Variant A, the equivalent address-check simplification, is retained:
it reduces routed standard-cell area by **10.54%** while preserving the fixed
benchmark's transaction counts, latency and throughput. B and C remain
reproducible experiments rather than default RTL. An optional four-beat burst
extension is supplied separately, with its own tests and measured cost.

The fabric has two masters and two slaves, 32-bit addresses, 128-bit data,
16 byte strobes, two-bit local IDs, and a master index added to downstream IDs.
Read and write paths use registered transaction state, per-slave arbitration,
and error-response handling. The baseline permits one outstanding transaction
per master across read/write and successful one/two-beat full-width aligned
INCR bursts. The address windows remain 0x00000000–0x0000FFFF and
0x00010000–0x0001FFFF. This work does not add coherency, atomic operations,
multiple outstanding transactions, or a clock-domain crossing.

## Provenance and experiment control

The historical reference is the original `baseline-v1.0.0` target commit
`2a1e8b627bee7cbfbe5aaac0ace28c454c413d0d`, English source commit
`6470dc03908be2f28f6806bda0736ee13345aa9f`. Experiment patches independently
apply to integrated commit `327a5736187d0206e9cf7e5b874063c2ce95fd91`.
The remote release tag was already reissued on November 14 to this integrated
commit (tag object `5c3bb817f1cb8d8251c31f71646adfd9b915c39e`), as documented
in the existing release notes. Its RTL, testbenches and fixed benchmark agree
with the historical frozen reference. The baseline tag and main branch are
not changed by this delivery; historical run manifests are preserved as recorded.

Source and library SHA-256 values, tool commands, seeds and completion status
are archived in [`results/lrc_implementation/run_2026-11-17`](../results/lrc_implementation/run_2026-11-17).
Patches in [`experiments/patches`](../experiments/patches) identify the exact
tested uncommitted RTL for each worktree; source hashes, rather than the
worktree HEAD alone, identify the experiments. All functional tests retain
the DUT protocol assertions, testbench monitors and scoreboard. The candidate
runner permits RTL changes while enforcing the frozen workload hashes.

## Tools and physical methodology

Actual licensed tools were VCS T-2022.06_Full64, Design Compiler
T-2022.03-SP2, and Innovus 21.18-s099_1. The module setup is recorded in the
shell runners. The technology is the LRC FreePDK45 OSU standard-cell library,
typical corner, 1.1 V, 27 C. Only the interconnect is synthesized; behavioral
masters/slave memories and interface adapters are excluded from cell area.

All six variants use the same 6 ns clock constraint, 0.05 ns uncertainty,
0.2 ns input/output delays, BUFX2 input drivers, and 0.005 pF output loads.
Synchronous reset remains timed. APR uses 45% initial core utilization,
12 um margins, power rings, placement, clock-tree synthesis, routing, and
post-route setup/hold and electrical repair. Reported area is standard-cell
area, not die/core area. The identical library exclusions are AOI21X1,
AOI22X1, DFFSR, NAND2X1, NAND3X1, NOR2X1 and TBUFX1: these source-library
cells specify zero maximum output capacitance. The library is not modified.

No foundry RC technology/capacitance table is supplied in this installation.
Extraction uses Innovus basic default capacitance and LEF resistance data.
Timing is therefore an educational single-corner comparison, not foundry
signoff or a guaranteed hardware Fmax. OCV analysis mode is enabled for
post-route optimization with nominal derates; no variation characterization
is claimed. External clock-source waveform/no-drive warnings remain in the
timing-check report; the timing paths show the inserted clock-tree delays.
No silicon power or multicorner signoff result is claimed.

## Independent changes and decisions

**A — simplify address legality.** In `rtl/common/axi3_pkg.sv`, replace the
33-bit end-address arithmetic with the equivalent restricted checks. A mapped
16-byte-aligned one/two-beat request crosses 4 KiB only when a two-beat burst
starts at page offset 0xFF0. Staying inside that page also stays within the
64 KiB slave window. This removes general arithmetic without changing any
accepted or rejected baseline request. A separate VCS test compares against
the original function over every mapped byte address and all length, size
and burst fields, plus 100,000 unmapped samples: **67,208,864 cases passed**.
This equivalence test enumerates binary inputs; it is not a formal proof of
four-state/X behavior or a gate-level sequential equivalence proof.

**B — change address payload selection.** In the read and write paths,
replace the dynamic-owner AR/AW payload selection with explicit one-hot
masked selection. The hypothesis was that this would reduce wide mux and
gating cost. Measured area increases 0.76% and setup margin decreases; the
benchmark does not improve. Reject B. Combining B with A also gives slightly
more area and less setup margin than A alone, so retain A alone.

**C — add a second read response slot.** In `rtl/read/axi_read_path.sv`,
add a tail entry, occupancy/error state, and push/pop handling. Downstream
RREADY remains registered with respect to upstream RREADY. Consecutive read
beats can be buffered without the original single-slot bubble. It adds
270 flip-flops across the two masters. Two-beat read latency improves from
7 to 6 cycles and benchmark throughput improves about 5%, but routed cell
area increases **29.67%**. Reject it for the default lightweight area objective;
it remains a useful alternative when read bandwidth matters more than area.

## Measured synthesis and APR results

| Variant | DC cell area (um²) | Routed cell area (um²) | Area vs baseline | Setup WNS (ns) | Hold WNS (ns) | Decision |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Baseline | 22210.09 | 19825.58 | — | +0.040 | +0.093 | Reference |
| A | 19726.56 | 17735.32 | −10.54% | +0.138 | +0.100 | Retain |
| B | 22243.88 | 19977.16 | +0.76% | +0.001 | +0.072 | Reject |
| C | 28504.34 | 25706.85 | +29.67% | +0.067 | +0.089 | Reject for default |
| A+B | 19760.35 | 17768.64 | −10.38% | +0.038 | +0.067 | Prefer A |
| Four-beat feature | 22208.21 | 19852.80 | +0.14% | +0.065 | +0.101 | Optional |

![Routed standard-cell area comparison](figures/lrc_area.svg)

Every final variant reports zero setup/hold violating paths, zero maximum
capacitance/transition violations, zero reported geometry DRC violations,
and clean connectivity in this flow. These checks do not replace LVS,
foundry DRC, IR-drop, antenna or multicorner signoff.

At the shared achieved 6 ns design point, area × period is 118953.47 um²·ns
for baseline and 106411.90 um²·ns for A, a 10.54% reduction. This reports
the common constrained operating point; no independent minimum-period sweep
was performed. The worst A post-route setup path starts at synchronous
`rst_n` and ends at a read-data register. WNS and full timing paths are
reported separately; simulation clock settings are never presented as Fmax.

## Functional verification and measurement

Each of A, B, C and A+B passes all 22 runner checks, including compilation,
controls, interface isolation, five positive seeds (1, 7, 42, 2026, 920819),
fixed benchmark comparison, seven expected-failure protocol tests and
coverage-report generation. Tests exercise reads/writes, bursts, IDs,
partial/zero WSTRB, stalls, arbitration/fairness, error responses, capacity
limits and reset. An expected failure passes only if its specified WID,
WLAST, BID, RID, RLAST, BRESP or RRESP assertion fires; watchdog, compilation
failure and arbitrary crashes do not count.

The testbench drives masters and behavioral slave memories. A scoreboard
records the accepted address, ID and beat count, updates reference memory
using byte strobes, and checks returned data/responses. Temporal assertions
check payload stability while stalled. The clock-edge monitor records an
AW/AR handshake and the final B/RLAST handshake; their cycle difference is
transaction latency. Total accepted W and R beats × 16 / elapsed cycles is
aggregate payload-slot throughput in bytes/cycle. It counts all beat bytes,
including unstrobed write lanes; it is not useful-byte throughput.

| Fixed workload | Baseline/A/B/AB cycles | C cycles | Read latency baseline → C | Write latency | Aggregate bytes/cycle baseline → C |
| --- | ---: | ---: | --- | --- | --- |
| Single master, one beat | 272 | 272 | 5 → 5 | 6 | 1.8824 → 1.8824 |
| Single master, two beats | 336 | 320 | 7 → 6 | 8 | 3.0476 → 3.2000 |
| Parallel slaves, two beats | 336 | 320 | 7 → 6 | 8 | 6.0952 → 6.4000 |
| Contended slave, two beats | 344 | 328 | 7 → 6 | 8.25 | 5.9535 → 6.2439 |

Baseline and A final routed netlists also pass zero-delay gate simulation
with the frozen five-seed functional suite and benchmark. Cell timing checks
are disabled only for that zero-delay mode; it does not validate timing.
RTL protocol assertions are not present in synthesized netlists, so the
seven deliberate protocol faults are checked at RTL, not claimed at gates.

A's positive interconnect URG report gives line 97.73%, condition 86.00%,
toggle 69.95%, FSM 77.78%, branch 87.88%, and assertion metric 100.00%.
These are scoped code/assertion metrics, not a complete functional-coverage
model or proof of correctness. Uncovered items include unexercised tracker
branches/states, reserved/constant address and payload bits, and condition
combinations. Module detail reports are preserved. Deliberate protocol
failures are excluded from the positive coverage database. Four-beat mode
does not have a separately collected coverage database.

## Optional feature: up to four-beat INCR bursts

The separate feature patch adds `MAX_SUCCESS_BEATS`, default 2, selected by
`AXI3_MAX_BURST_BEATS=4` for the tested extension. The package's shared
address legality function accepts three/four-beat requests and checks the
whole burst against page/window/overflow limits. Default mode retains A's
fast restricted check. Existing read/write beat counters and state machines
already handle these lengths, so no port or register-width change is needed.
ID routing, response buffering, arbitration and the one-outstanding limit
are unchanged. Width/alignment and INCR-only restrictions remain.

The benefit is moving up to 64 bytes per transaction with fewer address and
response handshakes per byte. The cost is a general end-address check:
routed cell area is **11.94% higher than A**, although only 0.14% above the
original baseline. Setup margin decreases from A's 0.138 to 0.065 ns at the
same constraint. Longer bursts can hold a shared slave longer and increase
another master's waiting time; this adds no preemption or concurrency.

Default feature-off mode passes the full frozen regression and coverage.
Feature-on mode passes five seeds over one/two/three/four beats, both masters
and slaves, all local IDs, WSTRB, stalls, contention, exact page/window ends,
crossing errors, mapped unsupported 5–16-beat requests, unmapped errors, and
reset during write/read activity. Seven exact fault assertions and interface
isolation also pass. The feature test prints 194 completed requests
(97 writes, 97 reads) before its reset-recovery phase for each seed.

The separate four-beat benchmark reports: single-master 464 cycles for
32 transactions/128 beats, parallel slaves 464 cycles for 64 transactions/
256 beats, and contention 476 cycles for 64 transactions/256 beats. Read
latency is 11 cycles; mean write latency is 12, 12 and 12.375 cycles.
These workloads move more data than the frozen two-beat benchmark and are
not presented as a like-for-like speedup.

## Failures, exclusions and reproducibility

Earlier exploratory clock/library configurations are not mixed into the
final table. A quota exhaustion produced incomplete output despite a tool
completion marker; those runs were invalidated, builds moved to scratch,
and nonempty-artifact validation added before the final reruns. Innovus's
`setDontUse` accepts one cell per call; the final flow uses `foreach` and
all variants were rerun. Superseded run metadata is retained explicitly.

An SDF gate-simulation probe failed the strict annotation check because the
typed-port adapter causes unsupported up-hierarchy interconnect annotation
warnings. The diagnostic logs are preserved in `failed_sdf_probe`; this was
not waived into a pass. Fully annotated timing simulation remains unvalidated.
Post-route STA and zero-delay gate functionality are separate completed
checks. Power, formal sequential equivalence, extracted transistor simulation
and foundry signoff were not performed.

Reproduction commands are in [`experiments/README.md`](../experiments/README.md).
Compact text logs and SHA-256 inventories are committed. Generated databases,
mapped/routed netlists, SDF/SPEF/DEF and waveforms remain outside Git; the
current full physical artifacts are under
`/tmp/axi3_lrc_artifacts_20261117/final_ppa`. Scratch storage is temporary;
the scripts regenerate these products. No baseline tag is moved, and the
delivery branches are offered as PRs without merging main.

An eight-slide summary is available as
[`lrc_final_presentation.pdf`](lrc_final_presentation.pdf); its LaTeX source is
included. Rebuild with `pdflatex -output-directory=/tmp/axi3-slides
docs/lrc_final_presentation.tex` after creating the output directory.

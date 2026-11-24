# Final profile 7 validation and fair comparison

Measured on LRC on November 24, 2026. This follow-up is based on PR #8
(`0540988e65a9756a5e76dbaadd04103940129004`), which depends on open PR #6
(`6f6a4efaba8e7e7a56d3232e106e77614069f609`). Neither PR was merged when
this work began. PR #7's four-beat extension is not included or enabled.
No CPU, DMA or production memory is developed: the endpoints are test models.

## Delivery decision and contracts

Select **A + profile 7: FAST + EARLY + SPLIT** for the final throughput-oriented
build. No additional fabric RTL edits were needed after reviewing and testing
PR #8; this change adds the explicit build selection, independent validation,
comparison tooling and documentation. The raw package default remains profile 0.

| Version | Address check | Scheduling | Per-master capacity |
| --- | --- | --- | --- |
| Original `baseline-v1.0.0` | Original widened calculation | Conservative | One read OR write total |
| A / profile 0 | Equivalent narrow address check | Conservative | One read OR write total |
| A / profile 3 | A | FAST + EARLY | One read OR write total |
| A / profile 7 | A | FAST + EARLY + SPLIT | One read AND one write, one per direction |

The live GitHub tag resolved to `327a5736187d0206e9cf7e5b874063c2ce95fd91`.
That exact existing local commit was used in a detached, unmodified checkout.
Historical provenance files contain earlier delivery identities; they were not
rewritten to pretend that historical measurements were made against today's tag.
The baseline tag, frozen sources/tests and historical results are unchanged.

A/profile 0 is not the original baseline. A preserves functionality through a
narrower equivalent address check. Profile 3 changes scheduling while preserving
per-master capacity. Profile 7 changes the architecture's parallel capacity and
cross-direction ordering contract. These are three distinct kinds of change.

For a read dependent on a write, the master must finish that write's **B
handshake before asserting the dependent ARVALID**. A pending write and a
parallel read have no extra ordering guarantee. Independent test streams use
disjoint addresses. No same-direction second address may be accepted before
that direction completes. Shared profiles retain the one-total contract.

The address map, 32/128-bit widths, 2/3-bit IDs, arbitrary WSTRB, successful
1/2-beat INCR subset, complete error beats, AW-first endpoint dependency,
registered isolation and coordinated synchronous active-low reset are retained.
FAST and EARLY do not introduce combinational READY lookahead. EARLY releases
a slave after final response capture, while preserving the upstream buffer.
Reset cancels outstanding traffic at both endpoints; it does not complete it.

## Explicit build and reproduction

```bash
# Fresh destinations are required. This entry always selects profile 7.
bash scripts/build_profile7.sh /tmp/axi3-final7-build

# Raw simulator builds: +define+AXI3_ARCH_PROFILE=7, then -f rtl/files.f.
# No definition means A/profile 0; values 0 and 3 remain reproducible.

# Obtain an immutable baseline checkout without moving any tag.
git fetch origin tag baseline-v1.0.0
git worktree add --detach ../axi3-final-baseline baseline-v1.0.0

# Full four-version RTL + synthesis/APR + gate validation and collection.
bash scripts/run_final_validation.sh /tmp/axi3-final-repeat ../axi3-final-baseline
```

The wrapper loads LRC `synopsys/2022` and `cadence/2022`. The explicit profile 7
build was itself executed successfully. Its uninstantiated-interface warning
comes from compiling the record top without an interface instance; interface
connectivity is separately exercised in the lockstep harness.

For individual stages, from this branch:

```bash
bash scripts/run_architecture.sh --profile 7 --final \
  --seeds 1 7 42 2026 920819 314159 271828 104729 --output /tmp/final7-rtl
bash scripts/run_lrc_implementation.sh --arch-profile 7 --clock-ns 6 \
  --output /tmp/final7-ppa
bash scripts/run_architecture.sh --profile 7 --final \
  --seeds 1 7 42 2026 920819 314159 271828 104729 \
  --netlist /tmp/final7-ppa/apr/routed.v --output /tmp/final7-gate
```

Repeat with profiles 0 and 3. For the original baseline add
`--baseline --source ../axi3-final-baseline --profile 0` to the architecture
runner and `--source ../axi3-final-baseline --arch-profile 0` to the physical
runner. Baseline ignores the unused profile definition; its RTL has no profile
controls. Its original controls test replaces the parameterized control test.

## Test additions and checking strategy

The frozen `tb_axi_interconnect.sv`, interface harness and benchmark are hashed
and retained. `run_architecture.py` creates a generated testbench using the
existing models, byte scoreboard, stability assertions, error/fault tasks and
capacity-aware architecture monitor. New code is in `tb/final/observer.svh` and
`tasks.svh`; every generated source and runner snapshot is retained locally.

* Dependent write/B/read checks cover both masters, both slaves, all four local
  IDs, both lengths and 21 masks for every combination. Masks include all 16
  single-byte lanes, zero, full, AAAA, 5555 and sparse 8001. The independent
  reference updates bytes from upstream intent; the model updates memory from
  downstream accepted W beats. Readback compares every byte, ID, RESP and LAST.
* Held-response tests cover both masters/slaves/directions and 1/2 beats. For a
  two-beat read the first beat is consumed before holding the final R for 64
  cycles. The other master uses the same slave. Payload/VALID and forwarded
  address counts are checked throughout; EARLY must permit the competitor to
  finish first, while non-EARLY must retain ownership.
* Same-direction capacity tests keep a second address pending while B/final R
  is held. Opposite-direction tests cover same/different slaves with one side
  blocked for 40 cycles: SPLIT must finish the other direction during that hold;
  shared profiles must wait. DECERR write/normal read and SLVERR read/normal write
  are also run concurrently, with protocol/data checks active.
* Boundary tests deliberately align a final downstream B/R capture with the
  other master's upstream completion. Different slaves are tested everywhere;
  same-slave overlap is tested when EARLY is enabled. Pending-next AW/B and
  AR/final-R coincidences are observed separately. Existing architecture
  controls check sticky ownership, release with a contender, fast handoff,
  stale-owner rejection, round-robin rotation and reset.
* Reset cases observe AW/AR accepted with downstream address stalled, partial W,
  B full, intermediate/final R full, and SPLIT read+write simultaneously live.
  With EARLY, the final buffered response has already released the slave.
  An independent ledger records each live direction as aborted exactly once.
  Outputs are checked during/after reset and a full write/read follows recovery.
* All original five seeds are retained and 314159, 271828 and 104729 are added.
  Existing random regressions remain. New bounded stress targets both slaves
  under simultaneous traffic. Channel-specific stateless xorshift schedules
  depend on seed/cycle/slave/channel, not handshake count. A forced opening
  bounds each downstream random gate's consecutive stall to three cycles;
  source W gaps are at most three cycles and upstream response delays at most
  four per beat/transaction. Under this test-only endpoint contract, each offered
  or accepted request must progress within a conservative 512-cycle bound.
  Permanently unready endpoints are not subjected to that fairness claim.

Seven exact expected-failure tests remain WID, WLAST, BID, RID, RLAST, BRESP
and RRESP. Passing requires the single matching AXI_PROTOCOL diagnostic and
expected assertion termination, with no watchdog or unrelated fatal/error.
At gates, synthesis-only netlists contain no such simulation assertions; those
negative tests are explicitly not run and are not counted as passing.

## Fresh physical results

Tools: VCS T-2022.06_Full64, Design Compiler T-2022.03-SP2, Innovus 21.18-s099_1.
Every row is a new execution, not a copy of November 17 results. Reproducing
several identical numbers is expected from unchanged sources and the same flow.
The initial sandbox DC license failure is preserved separately from the
successful licensed run outside the sandbox.

All variants use the same FreePDK45 educational typical library/corner (1.1 V,
27 C), library hashes, unchanged `flow/lrc/*.tcl`, 6 ns implementation clock,
0.05 ns uncertainty, 0.2 ns I/O delays, 0.005 pF output load, BUFX2 input drive,
45% initial utilization, two tool CPUs, placement/CTS/routing and post-route
setup/hold/DRV repair. RC is basic default capacitance plus LEF resistance.
The functional testbench clock remains 10 ns. No endpoint model is synthesized.

| Version | Routed cell area (um²) | FFs | Setup WNS (ns) | Hold WNS (ns) | Physical checks |
| --- | ---: | ---: | ---: | ---: | --- |
| baseline | 19825.578 | 824 | +0.040 | +0.093 | PASS |
| p0 | 17735.316 | 824 | +0.138 | +0.100 | PASS |
| p3 | 17790.224 | 826 | +0.203 | +0.075 | PASS |
| p7 | 17719.829 | 826 | +0.058 | +0.097 | PASS |

All four have zero reported max-capacitance/max-transition nets, clean geometry
DRC and clean connectivity. Positive final setup/hold WNS is checked separately
from flow completion. Profile 7 area changes by -10.62% versus original baseline
and -0.09% versus A/profile 0. The sub-percent difference from A is not established
across implementation seeds or technologies. Profile 7 has less setup margin
than profile 0 or 3. Passing 6 ns is not an Fmax measurement.

## Common workloads and fairness

The original four fixed benchmark scenarios are unmodified. Their cycles are:

| Version | Single 1 beat | Single 2 beats | Parallel slaves | Contended slave |
| --- | ---: | ---: | ---: | ---: |
| baseline | 272 | 336 | 336 | 344 |
| p0 | 272 | 336 | 336 | 344 |
| p3 | 272 | 336 | 336 | 343 |
| p7 | 272 | 336 | 336 | 343 |

The nine prior architectural workloads were also rerun, unchanged. For the
original two-beat single-master overlapping workload the new cycles are
457/457/410/264 (baseline/p0/p3/p7). The 73.1% throughput gain is measured
against profile 0; in this particular rerun baseline happens to have the same
cycles. That coincidence does not make the two reference implementations equal.

Seven additional common workloads use deterministic source data, addresses,
IDs, lengths, masks and independent read/write ranges. The first five alternate
1/2-beat bursts; pending-address mode reuses the prior two-beat pipelined drivers.
Backpressure mode uses absolute-cycle endpoint schedules. Sources assert legal
VALID independently of READY and hold payload until acceptance. Each direction
can wait with its next request; no attempt is made to force identical handshake
cycles. Elapsed cycles include admission waiting and request turnaround.

The collector compares each source's ordered address and W payload stream hashes
across all four designs, plus transactions, read/write beats and effective WSTRB
bytes. These checks passed. RTL and zero-delay gate counts, intent hashes and
cycles also match. Performance runs retain the same correctness checks.

| Workload | Transactions | Baseline cycles | p0 cycles | p3 cycles | p7 cycles | p7 gain vs baseline / p0 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| read_only | 24 | 216 | 216 | 216 | 216 | 0.00% / 0.00% |
| write_only | 24 | 240 | 240 | 240 | 240 | 0.00% / 0.00% |
| overlap_cross_slave | 48 | 409 | 409 | 362 | 240 | 70.42% / 70.42% |
| overlap_same_slave | 48 | 409 | 409 | 362 | 240 | 70.42% / 70.42% |
| contended_mixed | 96 | 417 | 417 | 369 | 292 | 42.81% / 42.81% |
| pending_next_address | 96 | 465 | 465 | 417 | 340 | 36.76% / 36.76% |
| bounded_response_backpressure | 96 | 493 | 493 | 435 | 324 | 52.16% / 52.16% |

Read-only and write-only show no benefit, an important counterexample to a
universal speedup claim. Shared-capacity profile 3 isolates scheduling benefits;
profile 7 adds overlap. EARLY's held-response comparisons also demonstrate work
behind a blocked endpoint, independently of aggregate benchmark throughput.

Throughput definitions:

* Beat-slot bytes/cycle = 16 × (accepted W beats + consumed R beats) / cycles.
* Effective write bytes/cycle = sum(popcount(WSTRB)) / cycles.
* Effective aggregate bytes/cycle = (16 × R beats + effective write bytes) / cycles.

These are aggregate workloads, not a physical bus frequency. Aborted/reset traffic
is not used in performance workloads. Exact read/write beat and byte totals are
in the JSON. Example profile 7 values follow.

| Workload | Read / write beats | Beat-slot bytes/cycle | Effective W bytes/cycle | Effective aggregate bytes/cycle |
| --- | ---: | ---: | ---: | ---: |
| read_only | 36 / 0 | 2.6667 | 0.0000 | 2.6667 |
| write_only | 0 / 36 | 2.4000 | 0.3625 | 0.3625 |
| overlap_cross_slave | 36 / 36 | 4.8000 | 0.3625 | 2.7625 |
| overlap_same_slave | 36 / 36 | 4.8000 | 0.3625 | 2.7625 |
| contended_mixed | 72 / 72 | 7.8904 | 0.5959 | 4.5411 |
| pending_next_address | 96 / 96 | 9.0353 | 2.5412 | 7.0588 |
| bounded_response_backpressure | 72 / 72 | 7.1111 | 0.5370 | 4.0926 |

## Latency and tail distributions

The first offer is the first rising edge observing request VALID, including
admission waiting. Acceptance is upstream AW/AR handshake. Completion is B or
final-R handshake. All intervals are cycle differences. Both definitions retain
per-request samples, mean, maximum and nearest-rank p50/p95/p99 (small finite
workload statistics, not a production tail guarantee). Read and write are separate.

The following compares the continuously pending mixed workload; each cell is
mean / p95 / maximum cycles. Full distributions for all workloads are in JSON.

| Version | Read offer→done | Write offer→done | Read accepted→done | Write accepted→done |
| --- | ---: | ---: | ---: | ---: |
| baseline | 24.88 / 25 / 26 | 25.62 / 26 / 34 | 7.00 / 7 / 7 | 8.17 / 8 / 16 |
| p0 | 24.88 / 25 / 26 | 25.62 / 26 / 34 | 7.00 / 7 / 7 | 8.17 / 8 / 16 |
| p3 | 22.90 / 23 / 24 | 23.67 / 24 / 31 | 7.00 / 7 / 7 | 8.15 / 8 / 15 |
| p7 | 21.50 / 22 / 24 | 25.38 / 26 / 28 | 10.96 / 11 / 13 | 12.94 / 13 / 15 |

More parallel admission can increase accepted-request latency under contention;
profile 7 is chosen for aggregate progress, not for minimum latency in every case.

## Test and functional coverage results

Counts below are runner entries, including tool/build entries; they are not all
independent functional scenarios. Every listed entry passed with actual return
codes retained locally. The shared frozen suite is run with all eight seeds on
baseline/p0/p3. It is **not run** on p7 because one-total-capacity expectations
conflict with SPLIT. Its fixed benchmark, isolation, wrapper lockstep and exact
seven fault cases are retained on p7, supplemented by capacity-aware tests.

| Version | RTL entries | Zero-delay gate entries | Per final seed accepted / completed / aborted | Completed reads / writes |
| --- | ---: | ---: | ---: | ---: |
| baseline | 41 | 34 | 1852 / 1846 / 6 | 923 / 923 |
| p0 | 41 | 34 | 1852 / 1846 / 6 | 923 / 923 |
| p3 | 41 | 34 | 1860 / 1854 / 6 | 927 / 927 |
| p7 | 33 | 26 | 1862 / 1854 / 8 | 927 / 927 |

Each of eight final seeds independently satisfies accepted = completed + aborted,
also separately per direction. Read/write beats and useful write bytes are
recorded. Existing architecture seeds separately complete 675 transactions
(336 writes/339 reads) before their older recovery exercises; those counts are
not substituted for the new reset ledger.

Functional coverage is automatically collected from observed handshakes/events
and post-check directed markers. A marker is printed only after its assertions
and byte comparisons pass. The collector fails for missing required bins; an
initial S1 W-stall hole and missing capture/completion coincidences were fixed by
adding traffic, not by removing requirements. This is functional coverage, not
new VCS code-coverage collection. Historical code percentages are not reused.

| Coverage group | Baseline / p0 | p3 | p7 | Miss / applicability |
| --- | ---: | ---: | ---: | --- |
| Master × slave × ID × length × exact mask, dependent W/B/R pairs | 672/672 | 672/672 | 672/672 | 0 misses per seed; both directions checked |
| Held final response: master × slave × direction × length | 16/16 | 16/16 | 16/16 | 0 misses per seed |
| Same-direction second-address blocking | 8/8 | 8/8 | 8/8 | 0 misses per seed |
| Opposite direction × same/different slave × held direction × master/slave | 16/16 | 16/16 | 16/16 | Shared waits; SPLIT progresses |
| Capture/completion alignment: slave × direction | 4/4 | 8/8 | 8/8 | Extra same-slave cases require EARLY |
| Reset phases | 6/6 | 6/6 | 7/7 | Simultaneous same-master R/W is N/A in shared mode |
| Each channel stall, both ports | Hit | Hit | Hit | 0 missing required channel/port bins |
| Upstream completion with pending next AW / AR | Hit | Hit | Hit | Actual same-edge events |
| Downstream final capture with upstream completion | Hit | Hit | Hit | Actual same-edge events |
| Simultaneous same-master live read/write | N/A | N/A | Hit | Forbidden by shared-capacity contract |
| Write DECERR / read SLVERR alongside normal opposite direction | Both masters | Both masters | Both masters | Response helpers check returned values |
| Seven exact protocol faults | 7/7 | 7/7 | 7/7 | RTL only; N/A in synthesized gates |

Each matrix bin has eight hits in the final RTL run and eight in gates. Detailed
per-bin values, channel/event counts, legal/N/A status and reset phases are in
`results/final_validation/run_2026-11-24/comparison.json`. The matrix is deliberately
bounded; there is no arbitrary all-fields Cartesian product.

Remaining coverage limits: no exhaustive three-way cross of all ownership,
response-capture, pending-address and error/reset events; no coverage of all
possible relative multi-channel stall schedules; no new proof of unreachable
internal FSM crosses. Those are **uncovered/unproven**, not exclusions used to
claim 100% design coverage. FAST unit controls pass, but this is not exhaustive
state-space exploration. No formal proof or sequential equivalence was run.

## Failures, limitations and evidence

* Sandbox execution could not reach the licensed tool service. Failed probe
  directories are preserved; licensed reruns outside the sandbox passed.
* One initial generated-bench compile failed because declarations followed model
  use; the declaration placement was corrected before final runs.
* Home quota interrupted intermediate RTL/gate compiles. Those failures remain
  recorded; final builds used local `/tmp` and were rerun into new directories.
  No interrupted build is labeled PASS.
* An optional fresh p7 maximum-delay SDF probe was attempted using the existing
  flow. VCS emitted `SDFCOM_UHICD`: output interconnect delays to up-hierarchy
  destinations were ignored. The runner rejected annotation warnings despite a
  zero compiler return code. This remains FAIL; a completed SDF timing simulation
  is not claimed. Repair requires a timing-aware boundary/annotation arrangement
  that retains output interconnect delays, followed by revalidation.
* Zero-delay gate simulation disables cell specify/timing checks and is only
  functional validation. STA is the separate 6 ns single-corner check. No Fmax
  sweep, power analysis, foundry signoff or multicorner RC is claimed.

Compact project-authored JSON is published. Raw tool transcripts, timing reports,
netlists, SDF/SPEF, library contents and compiled databases are not uploaded.
The complete durable text/netlist evidence archive and hash inventory are in
`../axi3_final_evidence_20261124` on LRC. Final run directories are
`/tmp/axi3_final_delivery_20261124/{rtl,gate}`; physical products are under
`/tmp/axi3_final_scratch_20261124/ppa/{baseline_retry,p0,p3,p7}`. Binary build and
APR databases in `/tmp` are temporary and can be regenerated; the archive retains
commands, return codes, source snapshots, source/workload/config/library hashes,
reports and final routed textual artifacts. The SDF failure is retained separately.

To regenerate the published aggregate from those actual runs:

```bash
python3 scripts/collect_final_validation.py \
  --runs /tmp/axi3_final_delivery_20261124 --output /tmp/axi3-final-aggregate-repeat
```

The collector rejects differing source/netlist hashes, physical settings,
workload intent, missing functional coverage, wrong counts, RTL/gate differences
and unaccounted reset cancellations. Results are workload- and flow-specific.

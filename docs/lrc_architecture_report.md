# AXI3 architecture experiments: performance and trade-offs

Measured on LRC, November 17, 2026. Reference: the retained address-check
optimization A in commit `6f6a4efaba8e7e7a56d3232e106e77614069f609` (PR #6).
This is a follow-on architecture study; it does not move the baseline tag,
modify main, or combine the separate four-beat feature from PR #7.

## Result and recommendation

Three independent architecture changes and all eight combinations were
implemented and measured. Retain the controls as selectable configurations.
Recommend **profile 7** when independent read/write admission is permitted:
it raises throughput by **73.1%** for the tested overlapping single-master
workload and **36.8%** for the contended two-master mixed workload. Its routed
cell area is **17,719.83 um²**, versus **17,735.32 um²** for reference A, with
positive setup/hold slack at the same 6 ns constraint.

Profile 3 retains one total outstanding transaction per master and provides
fast handoff plus early slave release. Profile 6 offers slightly less area
and lower mean admitted-transaction latency in the measured contention cases,
but lacks the fast same-master handoff. Profile 7 is the balanced recommendation
across all nine workloads, not a claim that it minimizes every latency metric.
The unconfigured RTL defaults to profile 0 for compatibility; selecting a
nonzero profile is an explicit build decision. All measured profiles remain
available for reproducibility rather than deleting the alternatives.

## Changes and correctness constraints

`AXI3_ARCH_PROFILE` selects three compile-time bits in `axi3_pkg.sv`.
Port widths, clock/reset, address map, ID routing, WSTRB, burst restrictions
and error policy remain unchanged. Only one/two-beat successful bursts are
used in this study. No additional 128-bit data buffers are added.

**Bit 0, FAST: reduce handoff bubbles.** `axi_master_tracker.sv` can reserve
an already waiting next request on the completion edge. Shared mode still
rotates read/write preference; split mode handles each lane independently.
`axi_arbiter.sv` can transfer ownership directly to the other eligible master
at release. It never regrants the old master's potentially stale request on
that edge. Both options remain registered: an endpoint input change cannot
immediately change an external output. Grants stay sticky until release.
The standalone module parameters default to the historical behavior, while
the fabric explicitly passes the selected profile settings.

**Bit 1, EARLY: release a slave after capturing its final response.**
The reference holds the slave until the upstream master consumes B or RLAST.
The experiment instead releases at the downstream B/final-R capture, while
the existing per-master buffer retains the response. An `issued_q` flag in
each read/write path prevents the still-live captured address from requesting
the slave again. The master slot stays occupied until its own response is
consumed, so a buffered response cannot be overwritten. RTL adds four issued
flags; mapped optimization yields a net increase of two flip-flops.

**Bit 2, SPLIT: one read and one write per master concurrently.**
Replace the shared tracker with independent read/write reservation and active
states. Reuse the separate address/data/response storage already present in
the two paths. Capacity is one outstanding read plus one outstanding write,
not arbitrary multi-outstanding traffic. Same-direction requests still wait
for completion. No reorder queue or wider transaction ID is needed.

The integration cost of SPLIT is a changed ordering contract: read and write
channels may proceed independently, including when their addresses overlap.
A master requiring a read to observe a preceding write must wait for its B
completion before issuing the dependent AR. No coherency, atomicity or new
cross-channel ordering guarantee is added. The new parallel workloads use
disjoint read/write addresses and do not assume such an ordering guarantee.

## Controlled physical comparison

Actual tools: VCS T-2022.06_Full64, Design Compiler T-2022.03-SP2 and Innovus
21.18-s099_1. Every profile uses the same RTL files with a recorded compile
definition, library hashes, 6 ns clock, 0.05 ns uncertainty, I/O constraints,
45% initial utilization and identical placement/CTS/routing/repair flow.
The reference rerun exactly reproduces A's previous routed cell area.

| Profile | Enabled changes | Routed area (um²) | Area vs reference | Flip-flops | Setup WNS (ns) | Hold WNS (ns) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 0 | Reference A | 17735.32 | — | 824 | +0.138 | +0.100 |
| 1 | FAST | 17821.20 | +0.48% | 824 | +0.090 | +0.090 |
| 2 | EARLY | 17724.99 | −0.06% | 826 | +0.172 | +0.088 |
| 3 | FAST + EARLY | 17790.22 | +0.31% | 826 | +0.203 | +0.075 |
| 4 | SPLIT | 17643.80 | −0.52% | 824 | +0.072 | +0.096 |
| 5 | FAST + SPLIT | 17736.72 | +0.01% | 824 | +0.057 | +0.104 |
| 6 | EARLY + SPLIT | 17638.64 | −0.55% | 826 | +0.048 | +0.051 |
| 7 | FAST + EARLY + SPLIT | 17719.83 | −0.09% | 826 | +0.058 | +0.097 |

All eight final profiles have zero reported setup/hold violating paths,
maximum-capacitance/transition violations, geometry DRC violations and
connectivity problems. Sub-percent area differences are small results from
this deterministic single implementation flow; they are not established
across placement seeds or technologies. Profile 7's setup margin is smaller
than the reference's even though its area is nearly identical.

This is the same educational FreePDK45 typical-corner 1.1 V, 27 C flow as
the previous report. It uses basic default capacitance and LEF resistance,
with the same seven zero-load library cells excluded. No foundry RC,
multicorner signoff, power measurement, silicon Fmax or minimum-period sweep
is claimed. A 6 ns constraint and a 10 ns simulation clock are different things.

## Workloads and measured performance

The four original fixed benchmark scenarios remain unchanged. All profiles
produce 272 / 336 / 336 cycles for its first three scenarios. Contention
takes 344 cycles for profiles 0/4 and 343 for the other profiles. Those
drivers generally finish one transaction before starting the next; they
cannot expose most cross-direction or queued-address benefits.

Nine supplementary deterministic workloads therefore use the same transaction
counts, addresses, burst lengths, data and byte masks across profiles. They
cover one/two masters, same/different slaves, independent read/write streams,
and continuous pending next addresses. Each direction remains limited to one
accepted transaction per master, even when the next address is waiting.

| Workload | Reference cycles | FAST only | EARLY only | SPLIT only | Profile 7 | Throughput gain, 7 vs 0 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| One master, read/write to different slaves | 457 | 410 | 457 | 264 | 264 | +73.1% |
| One master, read/write to same slave | 457 | 410 | 457 | 264 | 264 | +73.1% |
| Two masters, crossed slave targets | 457 | 410 | 457 | 264 | 264 | +73.1% |
| Two masters, mixed traffic to one slave | 465 | 417 | 464 | 387 | 340 | +36.8% |
| One master, pending next write address | 241 | 218 | 241 | 241 | 218 | +10.6% |
| One master, pending next read address | 217 | 194 | 217 | 217 | 194 | +11.9% |
| Two masters, pipelined writes to one slave | 387 | 340 | 340 | 387 | 340 | +13.8% |
| Two masters, pipelined reads to one slave | 339 | 292 | 292 | 339 | 292 | +16.1% |
| Two masters, pipelined mixed traffic to one slave | 465 | 417 | 464 | 387 | 340 | +36.8% |

The first workload moves 96 beats (48 transactions), giving 3.361 versus
5.818 bytes/cycle for profiles 0/7. The contended mixed workload moves
192 beats (96 transactions), giving 6.606 versus 9.035 bytes/cycle.
Throughput counts W/R beat slots ×16, including unstrobed write lanes;
it is not useful-byte throughput. The scope is these workloads, not a
universal 73% speedup claim.

![Area and throughput across the eight configurations](figures/architecture_tradeoffs.svg)

Two latency definitions are recorded separately: accepted AW/AR to final
B/R handshake, and first sampled request VALID to that final handshake.
The second includes admission waiting. For the one-master cross-slave case,
profile 0's mean request-to-completion latency is 17.04 read / 16.67 write
cycles, versus 8.00 / 9.00 for profile 7. Accepted-address latency remains
7 read / 8 write cycles; throughput improves by overlapping transactions.

For contended pipelined mixed traffic, mean accepted-address latency rises
from 7.00 / 8.17 to 10.96 / 12.94 cycles because more traffic can be admitted
concurrently. Mean request-to-completion latency instead falls from
24.88 / 25.63 to 21.50 / 25.38. Profile 6 gives 20.58 / 24.46 and the same
340 total cycles, but has slower single-master pending-address workloads.
The extra concurrency is therefore not a guarantee of lower admitted-request
latency for every transaction.

EARLY's benefit is clearer under backpressure. With M0 holding a captured
response for 40 cycles, M1's read completes at cycle 52 in the reference and
14 with EARLY; its write completes at cycle 54 versus 16. These are offsets
from the same deterministic test-case start. M0 still finishes at cycle
47 for read and 48 for write. EARLY allows useful work behind the stalled
master without overwriting its buffered response.

## Verification evidence and limits

All eight profiles pass five seeds (1, 7, 42, 2026, 920819), architecture
control tests, frozen interface-isolation probes, both benchmark sets and
all seven exact DUT protocol assertions. Each supplementary seed completes
675 transactions (336 writes, 339 reads) before reset-recovery tests. Tests
cover IDs, one/two beats, byte strobes, stalls, capacity, errors, contention,
sticky/fair grants, stale-owner rejection, reset and concurrent read/write.
SPLIT must demonstrate two simultaneous accepted transactions per master;
shared profiles must remain at one. Same-direction capacity is checked even
while a final response is held.

The frozen testbench and reference workload hashes are checked and remain
unchanged. Its models, byte-memory helpers, stability assertions and fault
injectors are reused. The additional monitor tracks read/write separately
and checks each lane's address, ID, beat count and completion independently.
Malformed traffic is tested with the original frozen scoreboard so an
additional scoreboard failure cannot preempt the required named DUT assertion.
No timeout, crash, unrelated assertion or missing completion counts as PASS.

Profiles 0–3 also pass the full original five-seed suite. Profiles 4–7
intentionally do not run its incompatible one-total-outstanding ordering and
capacity scenarios; their expanded capacity is tested by the supplementary
suite. This omission is explicit in the JSON results. The original fixed
benchmark, isolation test and exact seven fault cases still run for all eight.
The optional four-beat extension is not combined or revalidated in this study.

Profiles 0, 3, 6 and 7 pass routed zero-delay gate regressions with the same
positive scoreboards and workloads. Cell timing checks are disabled only in
that mode; no SDF timing simulation is claimed. Synthesized netlists do not
contain simulation-only protocol assertions, so negative assertion tests are
RTL checks, not counted at gates. Gate isolation waits 1 ns before taking
each unchanged-input snapshot to let reset/gate delta propagation settle;
all original perturbations and output-stability comparisons remain in place.
The initial snapshot race and the early supplementary-scoreboard fault probe
are preserved as resolved failures, not relabeled as passes.

Positive RTL coverage is collected separately for profiles 0 and 7. Profile
7 reports line 95.76%, condition 87.88%, toggle 73.08%, FSM 67.50%, branch
89.19% and assertion metric 100%. Remaining holes include inactive/reserved
payload bits, state/condition combinations and DRAIN states unreachable with
early release enabled. No complete functional-coverage model or formal
sequential equivalence is claimed. Other profiles do not have separately
collected coverage databases.

## Reproduction and artifacts

```bash
# Build with the recommended profile. Use fresh destinations.
bash scripts/run_architecture.sh --profile 7 --coverage --output /tmp/axi3-arch7-rtl
bash scripts/run_lrc_implementation.sh --arch-profile 7 --clock-ns 6 \
  --output /tmp/axi3-arch7-ppa
bash scripts/run_architecture.sh --profile 7 \
  --netlist /tmp/axi3-arch7-ppa/apr/routed.v --output /tmp/axi3-arch7-gate
```

Repeat with profiles 0–7 to reproduce the independent and combined comparison.
For direct simulator invocation use `+define+AXI3_ARCH_PROFILE=7`; DC uses the
runner's equivalent definition. Source and library hashes and the actual
profile definition are recorded for every run. The gate runner rejects a
profile/source mismatch against its physical manifest.

[`results/lrc_architecture/run_2026-11-17`](../results/lrc_architecture/run_2026-11-17)
contains aggregate machine-readable comparison data, seed/transaction
statistics, per-test PASS/FAIL, project source hashes and common constraints.
No tool-generated transcripts, environment fields, machine identifiers or
license metadata are included in the GitHub evidence. Numerical values and
test decisions are checked against the private original records and unchanged.

The complete unmodified evidence, including `raw_tool_transcripts.tar.gz`,
is retained on LRC in the sibling directory
`../axi3_architecture_private_evidence_20261117`. Its archive preserves the
original DC/APR console logs and timing reports byte for byte. The separate
redacted export is retained locally in
`../axi3_architecture_redacted_evidence_20261117`. Both include the actual
commands, exact assertion diagnostics, detailed reports and hash inventories.
Automatic approval review rejected tool artifact export, including the
redacted technical reports, so GitHub receives only code, this authored
report/presentation and compact aggregate results. The full local records
remain available for audit. `collect_architecture.py` and
`sanitize_architecture_evidence.py` reproduce the private evidence sets.

Large compiled databases, netlists, SDF/SPEF/DEF and waves remain in
`/tmp/axi3_arch_runs_20261117`, which is temporary scratch. The scripts
regenerate those products. No main merge or baseline tag change is part of
this delivery.

# Final comparison: four controlled versions

The latest full comparison was measured November 28, 2026. The November 30
organization adds access paths, representative simulations and image exports;
it does not create new APR/PPA results. See the [detailed review](final_delivery_review_20261128.md)
for exact commits, contracts, settings, complete tests, warnings and limitations.

The four designs are **Original baseline**, **Address-check simplification**,
**Slave reuse**, and **Parallel read/write** (selected final). Changes accumulate;
see [the design descriptions and legacy-name lookup](design_versions.md). Short
table labels below are Baseline, Address check, Slave reuse, and Parallel R/W.
Address-check simplification is not the original baseline. Slave reuse preserves
one total transaction per master; Parallel read/write adds one-read/one-write parallel
capacity. All four retain successful one/two-beat INCR. Thus parallel-design comparisons
measure a deliberate capacity change, not strict baseline architectural equivalence.

## Common workload efficiency

All versions use equal per-source transaction intent, addresses/data/IDs/lengths/
WSTRB and reproducible availability schedules. Latency/bytes definitions and RNG
details are retained in the detailed report. RTL cycles were checked against
APR-netlist zero-delay gate cycles. Throughput gain and cycle reduction are
different denominators and are both shown below.

| Workload | Baseline | Address check | Slave reuse | Parallel R/W | Parallel gain vs Baseline / Address check | Parallel cycle reduction | Slave reuse gain vs Address check |
|---|---|---|---|---|---|---|---|
| read_only | 216 | 216 | 216 | 216 | 0.00% | 0.00% | 0.00% |
| write_only | 240 | 240 | 240 | 240 | 0.00% | 0.00% | 0.00% |
| overlap_cross_slave | 409 | 409 | 362 | 240 | 70.42% | 41.32% | 12.98% |
| overlap_same_slave | 409 | 409 | 362 | 240 | 70.42% | 41.32% | 12.98% |
| contended_mixed | 417 | 417 | 369 | 292 | 42.81% | 29.98% | 13.01% |
| pending_next_address | 465 | 465 | 417 | 340 | 36.76% | 26.88% | 11.51% |
| bounded_response_backpressure | 492 | 492 | 439 | 329 | 49.54% | 33.13% | 12.07% |

Full [28-row throughput data](../results/final_validation/run_2026-11-28/workloads.csv)
includes completed transactions, read/write beats, slot bytes, useful WSTRB bytes,
cycles and all three bytes/cycle definitions. Full [latency data](../results/final_validation/run_2026-11-28/latencies.csv)
contains request-to-completion and accepted-address-to-completion, separately
for reads/writes, with mean/max/p50/p95/p99 and sample counts. Tails are finite
benchmark samples, not production statistical guarantees.

## Physical implementation at a common 6 ns constraint

| Variant | Cell area µm² | FF | Setup WNS ns | Hold WNS ns |
|---|---|---|---|---|
| Baseline | 19825.578 | 824 | 0.04 | 0.093 |
| Address check | 17735.316 | 824 | 0.138 | 0.1 |
| Slave reuse | 17790.224 | 826 | 0.203 | 0.075 |
| Parallel R/W | 17719.829 | 826 | 0.058 | 0.097 |

These are post-route DC/Innovus results, not just synthesis estimates. All four
reported timing/electrical/geometry-DRC/connectivity checks and zero-delay gate
regressions passed. Cell area is not die/core geometric area. The educational
single-corner RC flow is not foundry signoff; no Fmax or power result is claimed.

Parallel read/write area improves 10.62% versus Original baseline, but only 0.0873%
versus Address-check simplification. The latter is not a robust multi-placement
advantage. Slave reuse area is about 0.31% larger than Address-check simplification.
Parallel read/write has less setup slack than both preceding optimized designs.
Read-only and write-only have no throughput gain. In the pending workload,
Parallel read/write admitted read/write mean latency rises to 10.958/12.938 cycles
versus Address-check simplification's 7.000/8.167; pending-write request mean 25.375
is worse than Slave reuse's
23.667. Present these regressions alongside throughput improvements.

## Coverage and timing-simulation limits

| Variant | Line % | Condition % | Toggle % | FSM % | Branch % |
|---|---|---|---|---|---|
| Baseline | 98.18 | 97.0 | 73.09 | 77.78 | 90.91 |
| Address check | 91.41 | 89.81 | 73.05 | 63.64 | 76.92 |
| Slave reuse | 96.88 | 91.89 | 73.1 | 72.73 | 89.74 |
| Parallel R/W | 95.76 | 92.42 | 73.08 | 70.0 | 89.19 |

See [functional bins](../results/final_validation/run_2026-11-28/functional_coverage.json)
for hits/misses and applicability: dependent WSTRB/ID/length matrix 672/672 per
version, held/capacity/opposite/reset/ownership boundaries and conditional bounded
progress. Seven designated fault assertions pass at RTL; gate assertions are N/A.
Code branch/FSM/toggle gaps and unproven internal crosses remain; assertion 100%
does not imply exhaustive correctness.

The simulation clock is 10 ns; the implementation constraint is 6 ns. Neither is
an achieved Fmax measurement. Zero-delay gate simulation checks netlist behavior
without physical delays. The Parallel read/write SDF attempt failed strict annotation
(`SDFCOM_UHICD`: ignored up-hierarchy interconnect delay), so timing simulation
did not complete; other SDF versions were not run. This limitation is retained.

## Independent teammate route

[Optimization-attempts / ppa_comparison.md](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/blob/Optimization-attempts/docs/ppa_comparison.md)
reports skid/FIFO/16-beat/clock-gating work with DC ideal-clock timing and
vectorless power, different I/O/clock assumptions and no post-route result in
that report. Its gated netlists are reported as not simulated/formally checked.
These are independent experiments, not rows in this fair post-route table.
They were read for navigation and left unchanged.

Inspect [waves and layouts](evidence_guide.md) to connect these numbers to the
transaction behavior and routed implementation.

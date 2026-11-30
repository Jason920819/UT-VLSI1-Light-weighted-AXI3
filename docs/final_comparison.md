# Final comparison: four controlled versions

The latest full comparison was measured November 28, 2026. The November 30
organization adds access paths, representative simulations and image exports;
it does not create new APR/PPA results. See the [detailed review](final_delivery_review_20261128.md)
for exact commits, contracts, settings, complete tests, warnings and limitations.

Original baseline differs from A/profile 0. FAST+EARLY/profile 3 preserves one
total transaction per master; selected profile 7 adds one-read/one-write parallel
capacity. All four retain successful one/two-beat INCR. Thus profile 7 comparisons
measure a deliberate capacity change, not strict baseline architectural equivalence.

## Common workload efficiency

All versions use equal per-source transaction intent, addresses/data/IDs/lengths/
WSTRB and reproducible availability schedules. Latency/bytes definitions and RNG
details are retained in the detailed report. RTL cycles were checked against
APR-netlist zero-delay gate cycles. Throughput gain and cycle reduction are
different denominators and are both shown below.

| Workload | baseline | address_opt | fast_early | final_profile7 | p7 vs baseline/p0 throughput gain | p7 cycle reduction | p3 vs p0 throughput gain |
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
| baseline | 19825.578 | 824 | 0.04 | 0.093 |
| address_opt | 17735.316 | 824 | 0.138 | 0.1 |
| fast_early | 17790.224 | 826 | 0.203 | 0.075 |
| final_profile7 | 17719.829 | 826 | 0.058 | 0.097 |

These are post-route DC/Innovus results, not just synthesis estimates. All four
reported timing/electrical/geometry-DRC/connectivity checks and zero-delay gate
regressions passed. Cell area is not die/core geometric area. The educational
single-corner RC flow is not foundry signoff; no Fmax or power result is claimed.

Profile 7 area improves 10.62% versus original baseline, but only 0.0873% versus
address_opt. The latter is not a robust multi-placement advantage. Profile 3 area
is about 0.31% larger than profile 0. Profile 7 has less setup slack than profiles
0/3. Read-only and write-only have no throughput gain. In the pending workload,
profile 7 admitted read/write mean latency rises to 10.958/12.938 cycles versus
profile 0's 7.000/8.167; pending-write request mean 25.375 is worse than profile 3's
23.667. Present these regressions alongside throughput improvements.

## Coverage and timing-simulation limits

| Variant | Line % | Condition % | Toggle % | FSM % | Branch % |
|---|---|---|---|---|---|
| baseline | 98.18 | 97.0 | 73.09 | 77.78 | 90.91 |
| address_opt | 91.41 | 89.81 | 73.05 | 63.64 | 76.92 |
| fast_early | 96.88 | 91.89 | 73.1 | 72.73 | 89.74 |
| final_profile7 | 95.76 | 92.42 | 73.08 | 70.0 | 89.19 |

See [functional bins](../results/final_validation/run_2026-11-28/functional_coverage.json)
for hits/misses and applicability: dependent WSTRB/ID/length matrix 672/672 per
version, held/capacity/opposite/reset/ownership boundaries and conditional bounded
progress. Seven designated fault assertions pass at RTL; gate assertions are N/A.
Code branch/FSM/toggle gaps and unproven internal crosses remain; assertion 100%
does not imply exhaustive correctness.

The simulation clock is 10 ns; the implementation constraint is 6 ns. Neither is
an achieved Fmax measurement. Zero-delay gate simulation checks netlist behavior
without physical delays. Profile 7's SDF attempt failed strict annotation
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

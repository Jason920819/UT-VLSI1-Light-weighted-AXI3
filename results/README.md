# Results index

## Latest controlled four-way results

[run_2026-11-28](final_validation/run_2026-11-28/) is the latest complete measured
Original baseline / Address-check simplification / Slave reuse / Parallel read/write
comparison: [comparison JSON](final_validation/run_2026-11-28/comparison.json),
[cycles/bytes](final_validation/run_2026-11-28/workloads.csv),
[both latency origins and tails](final_validation/run_2026-11-28/latencies.csv),
[seed ledgers](final_validation/run_2026-11-28/seed_counts.csv),
[code coverage](final_validation/run_2026-11-28/code_coverage.csv),
[functional coverage](final_validation/run_2026-11-28/functional_coverage.json),
[source/workload/flow hashes](final_validation/run_2026-11-28/hash_manifest.json).

Use [four designs explained](../docs/design_versions.md#legacy-identifiers) to
translate historical `baseline/p0/p3/p7` keys and manifest/directory identifiers.
The table and commands use descriptive names; historical JSON/CSV and manifests
keep their original keys and hashes.

## New organization and explanation artifacts

[run_2026-11-30 inventory and hashes](repository_delivery/run_2026-11-30/)
records new seed-1 representative wave runs and exports of existing layouts.
[Simulation gallery](../artifacts/simulation/README.md) ·
[Layout gallery](../artifacts/layout/README.md) · [Evidence guide](../docs/evidence_guide.md).
These are not new ten-seed coverage or APR measurements.

## Preserved historical evidence

- [baseline_v1](baseline_v1/): frozen baseline reference.
- [lrc_simulation](lrc_simulation/): original functional simulation records.
- [lrc_implementation](lrc_implementation/README.md): earlier independent optimization experiments.
- [lrc_architecture](lrc_architecture/README.md): historical eight-profile exploration.
- [November 24 final validation](final_validation/run_2026-11-24/): earlier four-way checks.

Historical logs/results are preserved, not relabeled as newly executed. Raw current
tool reports/databases remain on LRC. SDF timing simulation has not passed.

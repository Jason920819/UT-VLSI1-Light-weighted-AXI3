# Aggregate architecture results

The GitHub evidence contains project results only:

- `comparison.json`: numeric area, timing, workload and latency comparison.
- `verification_summary.json`: seed counts and PASS/FAIL for RTL/gate tests.
- `source_manifest.json`: project source hashes and common constraints.
- `SHA256SUMS.json`: hashes of these aggregate files.

No tool-generated transcripts, environment fields, machine identifiers or
license metadata are included. Numerical results and test decisions are
checked against the complete local records and remain unchanged.

Full original evidence stays in the LRC sibling directory
`../axi3_architecture_private_evidence_20261117`; the redacted technical
export stays in `../axi3_architecture_redacted_evidence_20261117`.
Those local records include actual commands, tool logs, assertion diagnostics,
timing/DRC/connectivity reports, source/library hashes and inventories.
Tool artifact export was rejected by automatic review, so it is excluded
from the GitHub delivery. The executable reproduction scripts are included.

See [the architecture report](../../docs/lrc_architecture_report.md).

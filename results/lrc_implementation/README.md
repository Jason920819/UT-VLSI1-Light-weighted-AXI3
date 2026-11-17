# LRC implementation evidence

`run_2026-11-17/comparison.json` is the machine-readable physical comparison.
`ppa/<variant>` contains actual tool console logs, constraint reports, timing
paths, DRC/connectivity reports and source/library/flow manifests.
The final `stages` entries identify the executed flow; superseded APR records
are explicitly separated in `superseded_stages`. The initial flow hashes
describe the scripts at source-snapshot creation, before the final APR fix.

`regression/<variant>` preserves PASS/FAIL, seed/transaction statistics,
compile/simulation logs, exact assertion-fault evidence and URG text reports.
Baseline functional evidence is the previously completed frozen VCS run;
baseline synthesis/APR and routed gate simulation were rerun in this study.
`equivalence` contains A's 67,208,864-case address-check comparison.
`feature_isolation` contains the enabled-feature interface-isolation run.

`failed_sdf_probe` is intentionally **FAIL**, on an earlier routed probe:
unsupported hierarchy annotation warnings were not waived. It is not final
timing-simulation evidence. `invalid_quota_probes` records discarded runs;
no incomplete outputs contribute to the final table. Logs may mention a
completion marker even when outputs were missing, which is why the runner
now also checks required artifacts and report content.

`SHA256SUMS.json` covers the archived files except itself. Large physical
databases, circuit netlists, simulator executables and waves stay in scratch.
See [the report](../../docs/lrc_implementation_report.md) and
[reproduction commands](../../experiments/README.md).

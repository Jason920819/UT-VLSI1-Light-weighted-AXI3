# Baseline v1 Release Notes

## Documentation alignment and integration

At the project owner's explicit request, the published `baseline-v1.0.0`
reference is aligned with the integrated baseline and LRC verification delivery.
The release view uses `docs/baseline_v1_report.md` and the corresponding README
link. Its RTL, frozen testbench/workload and recorded benchmark inputs are
unchanged. The prior translated report is not part of the updated release tree.

This is a one-time, owner-authorized reference update for delivery documentation,
not an architecture optimization or a new performance measurement. After this
alignment, keep the tag fixed; correctness changes require a new patch version.

## Historical identities

| Record | Identity at the original validation run |
| --- | --- |
| Original annotated tag object | `ccc1c6c78682f37ab04a65986326b69600c01dcf` |
| Original tag target commit | `2a1e8b627bee7cbfbe5aaac0ace28c454c413d0d` |
| Selected LRC source commit | `6470dc03908be2f28f6806bda0736ee13345aa9f` |

The archived LRC provenance, run summaries, raw logs and SHA-256 inventories
retain those original identities. They describe what was actually used at run
time; do not rewrite them to substitute the refreshed reference. The annotated
tag now identifies the integrated release commit, which can be resolved with
`git rev-parse 'baseline-v1.0.0^{commit}'`.

Before updating the tag, verify all entries in
`results/baseline_v1/benchmark.json`'s `source_sha256` and the manifest's
`rtl_sha256` against both the original reference and the integrated tree. The
13 design/workload hashes must match. Check separately that the release tree
contains the current delivery report and no retired translated report.

## Reproduction

For an exact historical reproduction, use the recorded commit and tool version.
For the current integrated delivery, use the published tag, verify the frozen
input hashes and run the same regression. Historical identity fields used by the
LRC runner describe its frozen source reference; the reported `source_sha256`
values identify the actual validated compilation inputs. The LRC verification
records add no synthesis, timing or power claim.

Future optimization branches must preserve the same interface, functionality,
workload and comparison settings described in `baseline_comparison.md`.

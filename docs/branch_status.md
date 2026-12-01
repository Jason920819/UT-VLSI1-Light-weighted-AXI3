# Branch and pull-request guide

## Start from main

The consolidated final delivery combines the already verified lineage
#6 → #8 → #9 → #10 → #11 into main with complete commit history. Its four
[variant manifests](../configs/variants/) preserve original source identities;
main's unconfigured RTL still defaults to Address-check simplification. Use
`python3 scripts/variant.py build parallel_rw --output NEW_DIR` for the selected
Parallel read/write design. [The design-name lookup](design_versions.md)
explains legacy profile numbers. Historical test reports retain the dates, statuses and
commit IDs that were true when they were written.

## Integration and cleanup policy

| PR | Role | Disposition |
|---|---|---|
| #6 | Address optimization and physical flow | Included in final delivery |
| #8 | FAST / EARLY / SPLIT exploration | Included in final delivery |
| #9 | Explicit final profile and fair comparison | Included in final delivery |
| #10 | Pinned validation and audit | Included in final delivery |
| #11 | Four-version navigation, waves and layout | Included in final delivery |
| #3 | Earlier functional proposal | Superseded by frozen baseline #4 and final delivery; close without merging its alternative branch |
| #7 | Optional four-beat proposal | Deferred, excluded from selected one/two-beat final; close without merging, preserve branch and experiment |
| #2 | Independent structure_rework proposal | Leave unchanged for teammate review |

Original stacked PRs may be marked merged indirectly by GitHub once their
commits enter main. Any still-open included PR is closed with an explanation
only after checking its exact head is an ancestor of main. No squash/rebase,
force push, branch deletion or baseline-tag move is used. Closing a superseded
PR does not delete its branch. This page records the policy; the PR timeline
and Actions integration log show the actual completed operations.

The owner-authorized completion job in `.github/workflows/rtl.yml` is restricted
to same-repository PR #12 from `integration/final-delivery` to main, after the
original regression succeeds. It checks the exact tested head, original main,
protected refs and unchanged implementation/evidence paths before using the
normal merge API. `.github/final_delivery.json` records its fixed scope.
It cannot merge future PRs; their job condition is false. Repository-wide
auto-merge settings and branch protections are not changed. Completion evidence
is uploaded as the `final-integration-result` Actions artifact.

## Preserved independent work

- [Optimization-attempts](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/tree/Optimization-attempts): teammate skid-buffer, FIFO, 16-beat and clock-gating experiments, including [its PPA report](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/blob/Optimization-attempts/docs/ppa_comparison.md). No commits are merged from this branch.
- [structure_rework](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/tree/structure_rework): separate proposal; branch, head and PR #2 are unchanged.
- [feature/optional-four-beat](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/tree/feature/optional-four-beat): retained optional experiment, not selected final functionality.

All baseline, verification, implementation, architecture, validation and
organization branches remain available as provenance. Their number does not
mean that newcomers need to choose between them: main's README is the entry.
Do not delete or reset somebody else's branch as a cleanup step.

## Limits retained after merge

SDF timing simulation has not passed. Code-coverage gaps, educational RC and
single-corner/default-placement limitations remain. Merging does not turn
those pending items into completed signoff. No RTL, workload or physical-flow
behavior is changed by this final documentation/integration step.

# Repository guide

## Structure and reading order

```text
configs/variants/       four immutable source/settings contracts
rtl/, tb/, flow/        shared implementation, checked workloads and physical flow
scripts/variant.py     describe/build/test/implementation selector
scripts/export_waveforms.py  checked simulations with observation-only dumping
scripts/render_waveforms.py  actual VCD windows to PNG/VCD/viewer setup
scripts/export_layout.tcl    one real Innovus checkpoint per GUI session
docs/design_versions.md → project_overview.md → final_comparison.md → evidence_guide.md
results/final_validation/run_2026-11-28/   latest full four-way numeric evidence
results/repository_delivery/run_2026-11-30/ inventory and new artifact hashes
artifacts/simulation/<variant>/run_2026-11-30/  four readable cases
artifacts/layout/<variant>/run_2026-11-30/      core and upper routing
```

No shared RTL/test/flow files were moved. Original file lists/include paths and CI
remain valid. Historical results and reports were not rewritten. The November 17
presentation PDF is historical, not an updated final-results slide deck.

## Sources and branches

The November 30 organization started at PR #10 commit `1cf3fb8ce867e26f58a7e9d907d1a66005522a39`.
PR #10/#9/#8/#6 were all open at the initial November 30 inventory; historical
dependencies were #10 → #9 → #8 → #6 → main, followed by organization PR #11.
The consolidated final delivery targets `main`; use `main` for navigation and
see [branch status](branch_status.md) for the integration/cleanup policy.
The source/manifests still pin measured
code at `3a90aea52bf7bd52c296196f7f0b350dada4011f`; original baseline pins
`327a5736187d0206e9cf7e5b874063c2ce95fd91`.

The [before inventory](../results/repository_delivery/run_2026-11-30/inventory_before.json)
records every observed branch head and baseline tag object. Independent teammate
work stays on [Optimization-attempts](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/tree/Optimization-attempts),
including its [DC-only report](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/blob/Optimization-attempts/docs/ppa_comparison.md).
Its skid/FIFO/16-beat/clock-gating changes are not merged into the selected Parallel read/write design.
The separate [structure_rework](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/tree/structure_rework)
branch is linked only. No branches/tags are deleted, reset or force-pushed.

## Explicit builds and tests

Use Python 3.6+ for selector/runner, git, and the LRC course modules/licenses.
The selector creates detached source worktrees under `/tmp/axi3-delivery-sources`
and validates source SHA-256 values. Override with `--cache PERSISTENT_LOCAL_DIR`
if desired. Existing output directories are rejected. The baseline source is
its pinned original checkout, never Address-check simplification.

Use the descriptive command names below; [four designs explained](design_versions.md)
maps old profile numbers and directory names. Existing commands remain accepted.

```bash
for variant_name in baseline address_check slave_reuse parallel_rw; do
  python3 scripts/variant.py describe "$variant_name"
  python3 scripts/variant.py build "$variant_name" --output "/tmp/$variant_name-build-new"
  python3 scripts/variant.py test "$variant_name" --seeds 1 7 42 2026 920819 --output "/tmp/$variant_name-test-new"
done
# Optional fresh implementation; unnecessary when only exporting saved layouts:
python3 scripts/variant.py implementation parallel_rw --output /tmp/axi3-parallel-ppa-new
```

Each manifest records exact source commit, define, contract, file list, commands,
status and historical result entry. The describe action compiles nothing.
Implementation uses the existing common 6 ns DC/Innovus flow. The existing
`bash scripts/build_profile7.sh NEW_DIR` is a legacy entry for the same selected
Parallel read/write design; new instructions use `variant.py build parallel_rw`.

To reproduce the complete ten-seed four-way RTL/code-coverage, APR and routed gate
comparison, use the existing [November 28 commands](final_delivery_review_20261128.md#7-reproduction-evidence-retention-and-unresolved-items).
That long workflow is separate from the new artifact-only export.

## Generate new representative waves

```bash
python3 scripts/export_waveforms.py parallel_rw --output /tmp/axi3-parallel-waves-new
# Use Python with matplotlib installed for the deterministic VCD renderer:
python3 scripts/render_waveforms.py --variant parallel_rw --input /tmp/axi3-parallel-waves-new --output /tmp/axi3-parallel-images-new
```

Repeat with each stable variant name. The exporter runs a one-seed checked suite,
then unchanged fixed/common benchmarks with dumping off and on. Any changed
transaction event hash or failed assertion/scoreboard aborts the export.
Portable case VCDs contain actual sampled values with relative window timestamps.
The renderer dependency was installed in a temporary local environment; no tool
installation, repository permissions or paid setting was changed.

## Export an existing routed checkpoint

```bash
source /home/projects/Modules/init/bash
module load cadence/2022
export AXI3_CHECKPOINT=/absolute/local/path/routed.enc
export AXI3_IMAGE_DIR=/tmp/axi3-layout-export-new
xvfb-run -a -s '-screen 0 1600x1200x24' innovus -files scripts/export_layout.tcl -log /tmp/axi3-layout-export-new-log
```

Restore each design in a separate session. `dumpToGIF` exports the drawing only,
without window/account/license decorations. Convert GIF to PNG with Pillow if
publishing. Select identical fit/layers and inspect images before publishing.
Checkpoint provenance and durable LRC archive paths are in each layout manifest.
The durable checkpoint copies are compressed: extract `checkpoints.tar.gz` to a
fresh local directory, then select `checkpoints/<historical-variant>/routed.enc`.
The clock/tree data remains in the checkpoint; the second exported view is upper
routing, not a clock-only schematic. Do not relabel a regenerated checkpoint as
the historical run if a future cleanup requires rerunning APR.

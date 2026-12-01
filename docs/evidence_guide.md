# Evidence guide

## Locate each variant

| Variant | Fixed source / settings | Representative simulation | Real post-route layout |
|---|---|---|---|
| Original baseline | [manifest](../configs/variants/baseline.json) | [four cases](../artifacts/simulation/baseline/run_2026-11-30/README.md) | [core + upper routing](../artifacts/layout/baseline/run_2026-11-30/README.md) |
| Address-check simplification | [manifest](../configs/variants/address_opt.json) | [four cases](../artifacts/simulation/address_opt/run_2026-11-30/README.md) | [core + upper routing](../artifacts/layout/address_opt/run_2026-11-30/README.md) |
| Slave reuse | [manifest](../configs/variants/fast_early.json) | [four cases](../artifacts/simulation/fast_early/run_2026-11-30/README.md) | [core + upper routing](../artifacts/layout/fast_early/run_2026-11-30/README.md) |
| Parallel read/write | [manifest](../configs/variants/final_profile7.json) | [four cases](../artifacts/simulation/final_profile7/run_2026-11-30/README.md) | [core + upper routing](../artifacts/layout/final_profile7/run_2026-11-30/README.md) |


Directory names are historical identifiers; [this lookup](design_versions.md#legacy-identifiers)
maps them to descriptive names. Existing artifact files and hashes are unchanged.
The [results index](../results/README.md) links all comparison/latency/count/coverage
data. The [artifact manifest](../results/repository_delivery/run_2026-11-30/artifact_manifest.json)
records sizes and SHA-256. Each simulation manifest records source/profile/seed,
unchanged generated-harness hash and dump on/off event hashes; `windows.json`
identifies the original time window. Each layout manifest links the original
source, routed-netlist/checkpoint hashes, instance count, flow, area and constraint.

## Reading waves

PNG renders use real VCD transitions. Green dots mark rising-edge VALID&&READY;
amber crosses mark VALID&&!READY. LEN=1 means two beats, LAST marks the final beat,
WSTRB selects valid write bytes, and response fields show the returned status.
Images show low16 data for readability; VCD keeps all 128 bits plus full address,
IDs/strobes/control, both masters and ownership/buffer state. Values after a
completed transaction can remain on inactive buses; VALID defines relevance.

All four have the same normal, contention, backpressure and independent same-master
read/write request workloads. Only Parallel read/write admits one read and one write together;
the other variants demonstrate serialization. Normal dependent readback follows B.
Wave images explain behavior; screenshots alone are not the full correctness proof.

Open `gtkwave CASE.vcd CASE.gtkw` on a host with GTKWave, or import the VCD into an
available waveform viewer. GTKWave was absent on this LRC host; the actual VCDs
were parsed/rendered and the PNGs inspected. A full-window trace is retained locally.

## Reading layout images

These are actual Innovus post-route drawing exports from four separately restored
November 28 checkpoints, not diagrams or substitute versions. Full core/design and
upper routing views use the same fit, orientation, layer visibility and image size.
The upper routing view is not a clock-only tree. Cell area and geometric core/die
bounding boxes have different definitions and remain separately named.

## Publication and durable retention

Small authored JSON/CSV, curated VCDs/viewer setups and PNGs are published directly
in Git. No LFS, release quota, global permission or paid setting was changed.
GitHub's documented ordinary-file hard limit is 100 MiB; this delivery uses much
smaller files ([GitHub file guidance](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github)).
No additional LRC-specific publication grant is inferred: raw licensed transcripts,
library caches and checkpoints are kept private on LRC. Only project wave values,
authored summaries/hashes and decoration-free project layout images are published.

Durable new evidence directory:
`/home/ecelrc/students/cc82986/side_project/axi3_delivery_evidence_20261130/`.
It retains full VCDs, command/check logs, raw image exports and a byte-verified `checkpoints.tar.gz` containing
`checkpoints/{baseline,p0,p3,p7}/routed.enc` plus their data and textual fallback.
The new checkpoint copies were compressed after the home quota was reached; original
implementation directories and teammate work were not removed. Extract the archive
to a fresh local directory before using the checkpoint. Course installation/library paths
inside saved databases still require the LRC environment; do not publish them.
Text DEF/netlist/SDF/SPEF fallback and original hashes are retained with them.
The complete November 28 archive remains at
`/home/ecelrc/students/cc82986/side_project/axi3_final_evidence_20261128/`.
Neither retention copy depends solely on `/tmp`. Use authorized LRC filesystem
access to retrieve private evidence; no public download is claimed for it.

## Checks and remaining limits

Four selector build entries compiled on VCS; four one-seed architecture/final suites,
the seven exact negative assertions per suite, fixed/common benchmark dump-off and
dump-on runs passed. Full benchmark transaction events matched on/off and the common
seven workload metrics matched November 28. No RTL, original workload or physical
flow behavior was changed. Full layout exports were not APR reruns. The first
multi-design restore attempt hit Innovus's session guard; subsequent exports used
separate sessions, without disabling that guard. The published export Tcl was also
checked in its own baseline session. New manifests include artifact hashes, and
the local database identity matches the reported netlist/instance counts.

SDF timing simulation remains unsuccessful; no new SDF attempt was made here.
Existing code-coverage gaps, unproven schedules/internal state crosses, educational
RC and single-corner/default-placement limitations remain in the final comparison.
No new full ten-seed coverage run or physical optimization is claimed. No missing
artifact was replaced with a placeholder. Historic November 17 slides were not
silently rewritten to appear current.

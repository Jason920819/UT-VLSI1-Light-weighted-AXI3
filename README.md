# Lightweight AXI3 interconnect

A working two-master/two-slave restricted AXI3 interconnect: 32-bit addresses,
128-bit data, byte writes, registered channel storage, arbitration and error responses.
The selected final design is **Parallel read/write**: address-check simplification,
faster slave handoff, earlier slave release and independent read/write admission.
Successful transactions remain **one/two-beat INCR**; this delivery adds no four/16-beat feature.

## Start here

1. [Four designs explained](docs/design_versions.md): what each version changes, with a legacy-name lookup.
2. [Project overview](docs/project_overview.md): operation and capacity/ordering contracts.
3. [Final comparison](docs/final_comparison.md): measured simulation and post-route results.
4. [Repository guide](docs/repository_guide.md): directories and reproduction commands.
5. [Evidence guide](docs/evidence_guide.md): data, portable waves, layout images and retention.

## Four designs, named by what they do

| Design | Command name | Change from the preceding design | Per-master capacity |
|---|---|---|---|
| [Original baseline](configs/variants/baseline.json) | `baseline` | frozen reference implementation | one read OR one write |
| [Address-check simplification](configs/variants/address_opt.json) | `address_check` | equivalent boundary checks with simpler combinational logic | one read OR one write |
| [Slave reuse](configs/variants/fast_early.json) | `slave_reuse` | faster handoff; release the slave after buffering its final response | one read OR one write |
| [Parallel read/write — selected final](configs/variants/final_profile7.json) | `parallel_rw` | independent read and write admission slots | one read AND one write |

The changes accumulate down the table. You do not need a profile number to use
these commands. [Legacy identifiers](docs/design_versions.md#legacy-identifiers)
remain in pinned manifests, old scripts and evidence paths for reproducibility.
The original baseline is a separate frozen source, not the address-simplified design.
For a dependent readback, wait for the write response handshake before presenting
the read request. A raw RTL build without an explicit define selects the
address-simplified shared-capacity design, **not** the selected final design.

```bash
python3 scripts/variant.py describe parallel_rw
# Fresh output directories; LRC course tools/licenses required for build/test.
python3 scripts/variant.py build parallel_rw --output /tmp/axi3-parallel-build-new
python3 scripts/variant.py test parallel_rw --seeds 1 7 42 2026 920819 --output /tmp/axi3-parallel-test-new
```

Replace `parallel_rw` with another command name from the table. The wrapper validates and compiles
the manifest's fixed source commit; it never copies four diverging RTL trees.
The baseline is a separate immutable git worktree. Commands for implementation,
complete four-way comparison and artifact generation are in the repository guide.

## Results you can inspect

- [Four-version data index](results/README.md): comparison, latency, seed counts and coverage.
- [Simulation gallery](artifacts/simulation/README.md): four cases per variant, PNG + VCD + viewer setup.
- [Post-route layout gallery](artifacts/layout/README.md): actual core and upper-routing images per variant.
- [Detailed November 28 review report](docs/final_delivery_review_20261128.md): exact measured SHA, checks and warnings.

The November 30 waves are new seed-1 simulations of unchanged workloads.
Layout images are newly exported from the November 28 routed checkpoints;
they are not new APR measurements. Raw tool logs/checkpoints remain on LRC.
SDF timing simulation has **not passed**. Zero-delay gate results are functional
checks; cycle throughput and simulation clock are not achieved hardware Fmax.

## Open a version

| Version | Configuration | Waves | Post-route layout |
|---|---|---|---|
| Original baseline | [source and settings](configs/variants/baseline.json) | [four cases](artifacts/simulation/baseline/run_2026-11-30/README.md) | [core and routing](artifacts/layout/baseline/run_2026-11-30/README.md) |
| Address-check simplification | [source and settings](configs/variants/address_opt.json) | [four cases](artifacts/simulation/address_opt/run_2026-11-30/README.md) | [core and routing](artifacts/layout/address_opt/run_2026-11-30/README.md) |
| Slave reuse | [source and settings](configs/variants/fast_early.json) | [four cases](artifacts/simulation/fast_early/run_2026-11-30/README.md) | [core and routing](artifacts/layout/fast_early/run_2026-11-30/README.md) |
| Parallel read/write | [source and settings](configs/variants/final_profile7.json) | [four cases](artifacts/simulation/final_profile7/run_2026-11-30/README.md) | [core and routing](artifacts/layout/final_profile7/run_2026-11-30/README.md) |

## Independent teammate work

[Optimization-attempts](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/tree/Optimization-attempts)
contains the teammate's independent skid-buffer/FIFO, 16-beat and clock-gating experiments;
see its [PPA comparison](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/blob/Optimization-attempts/docs/ppa_comparison.md).
Its DC-only estimates use different constraints and are not pooled with our post-route table.
[structure_rework](https://github.com/Jason920819/UT-VLSI1-Light-weighted-AXI3/tree/structure_rework)
is a separate branch with its own status. Neither branch is modified or merged here.

## Integration and history

Common source stays in `rtl/`, `tb/`, `scripts/` and `flow/`; compile in `rtl/files.f` order.
Use [specifications](docs/specifications.md), [interfaces](docs/interfaces.md) and the
[integration guide](docs/read_write_design_and_integration.md). The public interface
top is `axi_interconnect_if_top`; the packed-record implementation top is
`axi_interconnect_top`. This is a deliberately restricted subset, not full AXI3 compliance.
Historical baseline/implementation/architecture reports and results remain unchanged.

The final delivery is consolidated for `main` with complete commit history.
All original branches and `baseline-v1.0.0` are retained. See the
[branch and PR guide](docs/branch_status.md) for integrated history, superseded
proposals and independent teammate work. Contributors can start from `main`;
select a pinned variant explicitly when reproducing measurements.

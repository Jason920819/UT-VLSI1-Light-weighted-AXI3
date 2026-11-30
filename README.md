# Lightweight AXI3 interconnect

A working two-master/two-slave restricted AXI3 interconnect: 32-bit addresses,
128-bit data, byte writes, registered channel storage, arbitration and error responses.
The selected final version is **final_profile7** (FAST + EARLY + SPLIT).
Successful transactions remain **one/two-beat INCR**; this delivery adds no four/16-beat feature.

## Start here

1. [Project overview](docs/project_overview.md): operation, contracts and four variants.
2. [Repository guide](docs/repository_guide.md): directories, branch dependencies and commands.
3. [Final comparison](docs/final_comparison.md): measured simulation and post-route results.
4. [Evidence guide](docs/evidence_guide.md): data, portable waves, layout images and retention.

## Four explicit variants

| Stable name | Selection | Source | Per-master capacity |
|---|---|---|---|
| [baseline](configs/variants/baseline.json) | original baseline-v1.0.0 | pinned original checkout | one transaction total |
| [address_opt](configs/variants/address_opt.json) | A / profile 0 | common pinned optimized RTL | one transaction total |
| [fast_early](configs/variants/fast_early.json) | A / profile 3 | common pinned optimized RTL | one transaction total |
| [final_profile7](configs/variants/final_profile7.json) | A / profile 7; selected final | common pinned optimized RTL | one read plus one write |

See [variant manifests](configs/variants/). Profile 0 is **not** the original baseline.
Wait for the write B handshake before presenting a dependent read ARVALID.
The raw package default is profile 0, so always select the desired profile explicitly.

```bash
python3 scripts/variant.py describe final_profile7
# Fresh output directories; LRC course tools/licenses required for build/test.
python3 scripts/variant.py build final_profile7 --output /tmp/axi3-p7-build-new
python3 scripts/variant.py test final_profile7 --seeds 1 7 42 2026 920819 --output /tmp/axi3-p7-test-new
```

Replace `final_profile7` with any stable name. The wrapper validates and compiles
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
| baseline | [source and commands](configs/variants/baseline.json) | [four cases](artifacts/simulation/baseline/run_2026-11-30/README.md) | [core and routing](artifacts/layout/baseline/run_2026-11-30/README.md) |
| address_opt | [source and commands](configs/variants/address_opt.json) | [four cases](artifacts/simulation/address_opt/run_2026-11-30/README.md) | [core and routing](artifacts/layout/address_opt/run_2026-11-30/README.md) |
| fast_early | [source and commands](configs/variants/fast_early.json) | [four cases](artifacts/simulation/fast_early/run_2026-11-30/README.md) | [core and routing](artifacts/layout/fast_early/run_2026-11-30/README.md) |
| final_profile7 | [source and commands](configs/variants/final_profile7.json) | [four cases](artifacts/simulation/final_profile7/run_2026-11-30/README.md) | [core and routing](artifacts/layout/final_profile7/run_2026-11-30/README.md) |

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

# Lightweight AXI3 Interconnect - Final selectable architecture

Functional, deliberately conservative 2-master x 2-slave AXI3 **restricted subset**.
The frozen reference is the annotated tag `baseline-v1.0.0`; develop optimizations
on separate branches. A baseline is a correct reference implementation, not a
claim that synthesis tools must disable their normal logic optimizations.

The fabric provides 32-bit addresses, 128-bit data, 1/2-beat INCR bursts,
16-bit byte strobes, local/extended IDs of 2/3 bits, one total transaction per
master, independent read/write slave slots, two levels of round-robin scheduling,
registered channel storage, and complete error responses for rejected requests.
It contains no CPU, DMA or memory macro; those are external endpoints.

## Final profile 7 delivery

Select **FAST + EARLY + SPLIT** with:

```sh
bash scripts/build_profile7.sh build/final_profile7
```

The raw RTL still defaults to A/profile 0. Profile 3 preserves one total
transaction per master; profile 7 allows one read plus one write. Wait for B
before offering a dependent AR. The frozen baseline tag remains unchanged.
See [final validation and fair comparison](docs/final_optimization_validation.md)
for measured results, test capabilities, evidence and limitations. Historical
baseline descriptions below describe the baseline contract.

## Start here

- [Delivery report](docs/baseline_v1_report.md): what was built,
  how the system operates, validation, remaining work and future improvements.
- [English design and integration guide](docs/read_write_design_and_integration.md).
- [Frozen specifications](docs/specifications.md) and [interfaces](docs/interfaces.md).
- [Architecture decision](docs/decisions/0001-baseline-v1.md).
- [Validation record](docs/validation_results.md).
- [Comparison and preservation procedure](docs/baseline_comparison.md).
- [Recorded machine-readable reference](results/baseline_v1/).
- [Release notes and provenance](docs/baseline_release_notes.md).

## Reproduce

```sh
# Python 3.9+, Verilator 5.x, GNU make and a suitable C++ compiler.
python3 scripts/check_syntax.py
python3 scripts/run_regression.py
# Optional local generic synthesis: Yosys with the slang frontend.
python3 scripts/run_synthesis.py
python3 scripts/compare_results.py
```

`VERILATOR` and `YOSYS` may select portable tool executables. Set their tool
environments as required by the distribution. Builds and logs stay in `build/`.
GitHub Actions runs lint, controls, interface-isolation checks, five seeded
scoreboard tests, seven expected-failure protocol checks and deterministic
benchmarks, and uploads the logs. Generic synthesis is a separate local check.

The public integration top is `axi_interconnect_if_top` with `axi3_if` modports.
The equivalent `axi_interconnect_top` uses packed records in ascending unpacked
arrays `[0:1]` and is the synthesis/comparison top. Compile `rtl/files.f` in order.
Both forms are tested in lockstep. Instantiate master-side interfaces with
2-bit IDs and slave-side interfaces with 3-bit IDs.

This baseline chooses the streaming core derived from PR #3 and a thin interface
wrapper. It does not adopt PR #2's 4/5-bit IDs, 16-beat endpoint buffering or
alternative top. Do not merge those architectures without an explicit porting
change. The new baseline PR supersedes the earlier implementation proposals.

## Limits

No multi-outstanding, write interleaving, locked/exclusive accesses, narrow or
unaligned successful transfers, CDC, burst splitting, speculative bypass or
same-cycle queue refill. Rejected addresses finish with DECERR or SLVERR;
malformed endpoint ID/LAST traffic triggers simulation assertions and requires
coordinated reset in hardware. This is not a full AXI3 compliance claim.
Technology-mapped area, achieved Fmax, power, VCS and physical signoff remain
course-environment work in the original reference. VCS functional simulation
has since been completed on LRC; see [the LRC report](docs/lrc_simulation_report.md)
and its archived logs. A 10 ns simulation clock is not a timing result.

## LRC functional simulation

This delivery retains optimization A (equivalent narrow address checking).
The frozen baseline remains available at its tag; use candidate mode for this
branch. The testbench and benchmark remain frozen.

```sh
bash scripts/run_lrc_simulation.sh --candidate --coverage
# Use a fresh destination when repeating; existing results are never overwritten.
bash scripts/run_lrc_simulation.sh --candidate --coverage --output build/lrc_repeat \
  --archive results/lrc_simulation/run_repeat
```

The wrapper loads `synopsys/2022`. VCS and its runtime need access to the LRC
license server. The Python runner works with LRC's Python 3.6.8, preserves the
testbenches, checks the frozen workload hashes, uses VCS runtime seeds and
keeps all assertions enabled. Coverage is optional and uses VCS/URG; it requires
the corresponding licenses. No synthesis, STA, power or physical flow is run.

## LRC implementation and independent optimizations

The [implementation report](docs/lrc_implementation_report.md) compares three
independent RTL changes, their combination, and an optional four-beat feature.
A reduces routed cell area by 10.54% at the shared 6 ns constraint without
changing fixed-benchmark cycles. Actual DC/Innovus/VCS logs and hashes are in
[results/lrc_implementation](results/lrc_implementation/README.md).
The [experiment guide](experiments/README.md) reproduces each variant, including
rejected changes. An [eight-slide PDF](docs/lrc_final_presentation.pdf) summarizes
the results and limitations. The physical estimates use an educational RC model;
no foundry signoff, achieved Fmax or power result is claimed.

```sh
bash scripts/run_lrc_implementation.sh --clock-ns 6 --output /tmp/axi3-ppa
```

## Architecture profiles

The [architecture report](docs/lrc_architecture_report.md) measures fast
handoff, early slave release and independent read/write admission, separately
and in all eight combinations. Profile 7 improves the tested overlapping
read/write workload by 73.1% and contended mixed throughput by 36.8%, at nearly
the same area as A. Gains depend on workload; the original fixed benchmark
is also preserved. Profile 0 remains the unconfigured compatibility default.

```sh
bash scripts/run_architecture.sh --profile 7 --coverage --output /tmp/axi3-arch7-rtl
bash scripts/run_lrc_implementation.sh --arch-profile 7 --clock-ns 6 \
  --output /tmp/axi3-arch7-ppa
```

Profile 3 keeps one total outstanding transaction per master. Profile 7 permits
one read plus one write, so dependent read-after-write traffic must wait for B
before issuing AR. The report documents other configuration choices, timing
margin, queueing latency, coverage and reproducible routed gate checks.

Latest validation: [November 28 final merge-review handoff](docs/final_delivery_review_20261128.md).

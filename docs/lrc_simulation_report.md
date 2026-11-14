# LRC AXI3 Baseline Functional Simulation Report

Date: 2026-11-13, America/Chicago. Result: **PASS on the actual LRC VCS simulator**.
Scope: RTL functional simulation and regression only. No architecture changes.

## Source identity and frozen reference

- Repository: `Jason920819/UT-VLSI1-Light-weighted-AXI3`.
- Selected English-document source: `baseline/axi3-v1`, commit
  `6470dc03908be2f28f6806bda0736ee13345aa9f`.
- Immutable reference: annotated tag `baseline-v1.0.0`, tag object
  `ccc1c6c78682f37ab04a65986326b69600c01dcf`, pointing to commit
  `2a1e8b627bee7cbfbe5aaac0ace28c454c413d0d`.
- All 13 design/workload SHA-256 entries in the frozen `benchmark.json` match,
  including the nine RTL files, `rtl/files.f`, the interconnect testbench,
  interface harness and original `scripts/run_regression.py`.
- All ten `rtl_sha256` entries in the frozen manifest match. The same design and
  workload files also match the tag's Git blob hashes. The source branch differs
  from the tag only in README, the English delivery report, syntax/language check
  and CI workflow; no RTL or testbench difference exists.
- All 42 source blobs were fetched through the authenticated GitHub connector
  and independently verified using Git's blob SHA-1 calculation. Direct HTTPS
  clone lacked command-line GitHub credentials. The exact source Git tree and
  commit were restored locally and their hashes verified; this was not a new
  source snapshot commit masquerading as the upstream commit.

See [source provenance](../results/lrc_simulation/source_provenance.json) for
the complete source/tag blob lists. `main` was not used as the baseline.
The delivery branch is `verification/lrc-simulation`, based on the selected
baseline commit. The PR targets `baseline/axi3-v1` as a focused follow-up to the
still-open baseline PR #4; no merge or direct push to `main` is performed.
Neither the source branch nor the baseline tag is moved by this delivery.

The identifiers above record the original LRC execution. A subsequent,
owner-authorized release-document alignment is described in
[release notes](baseline_release_notes.md). The published tag reference changes
for that alignment, while all frozen RTL/workload hashes remain identical. This
report and its archived provenance/log inventories retain the original run-time
identities; the document alignment is not a new LRC simulation claim.

## Environment and reproducible command

- Host: `kamek.ece.utexas.edu`, Linux x86_64, RHEL 8 kernel.
- VCS compiler/runtime: `T-2022.06_Full64`, build May 31 2022.
- VCS executable: `/usr/local/packages/synopsys_2022/vcs/T-2022.06/bin/vcs`.
- URG: `T-2022.06`; GCC/G++ 8.5.0; Python 3.6.8.
- LRC initialization: `/home/projects/Modules/init/bash`; module
  `synopsys/2022` supplies tool paths and configured license-file paths.
- License availability was verified by successful compilation, simulation,
  coverage instrumentation, collection and URG reporting, not inferred from
  `vcs -ID` alone. No license key contents are copied into this repository.

The account's `.profile`/`.cshrc`, installed module definition and existing VCS
simulation logs were inspected. Course materials under
`/home/projects/courses/fall_26/ece460r382m/lab2/parta.html` describe NC Verilog
launched from Virtuoso for schematic labs. They do not provide an AXI3
SystemVerilog regression command. The course `src/cmd_fl` documents file lists,
timescales and the SystemVerilog switch. For this standalone RTL task, the
installed LRC VCS module and the existing local `vcs -full64 -sverilog` flow were
used; no schematic, netlist or physical-design procedure was invoked.

Executed final command, from the repository root:

```sh
bash scripts/run_lrc_simulation.sh --coverage --output build/lrc_final \
  --archive results/lrc_simulation/run_2026-11-13
```

For another run, choose fresh output/archive names. Existing evidence is never
overwritten. To omit coverage, omit `--coverage`; functional tests and assertions
remain enabled. Network access to the configured LRC license server is required.

The VCS runner compiles `rtl/files.f` in its original order (package, interface,
RTL), then the interface harness and selected testbench. It uses
`-full64 -sverilog -assert svaext+enable_hier -timescale=1ns/1ps` and supplies
both `+SEED=N` and VCS's `+ntb_random_seed=N`. It never passes Verilator flags.
Runtime `-assert finish_maxfail=1` terminates after an assertion failure; no
assertion is removed or disabled. The original DUTs, scoreboards, assertions,
test content and expected answers are unchanged.

## Results actually observed

| Item | Actual result | Evidence |
| --- | --- | --- |
| Three compile/elaboration/link jobs | PASS | `*_compile.log` |
| Control tests | PASS | `tb_axi_controls_seed_1.log` |
| Between-edge interface isolation | PASS, 176 perturbations | `tb_axi_isolation_seed_1.log` |
| Five full legal/error/reset regressions | PASS | `tb_axi_interconnect_seed_*.log` |
| Public interface/core lockstep | PASS throughout all interconnect tests | Same logs and unchanged TB check |
| Seven deliberate protocol violations | PASS: exact intended assertion observed | `fault_*.log` |
| Four deterministic benchmark scenarios | PASS: exact frozen-reference match | `benchmark.log`, `summary.json` |
| Coverage collection and three URG reports | PASS | `*_urg.log`, `*_coverage/` |

Each full seed checks read/write data, 1/2-beat bursts, the master/slave/ID matrix,
all 16 single-byte WSTRB lanes and zero/full/alternating/sparse masks,
backpressure and payload stability on all five channels, arbitration/fairness,
the one-total-outstanding capacity limit, complete error responses for declared
lengths 1..16, rejected-request isolation, concurrency, and coordinated reset
during multiple in-flight phases. Coverage comes from the preserved tests;
there is no claim of exhaustive AXI3 protocol compliance.

| Seed | Total simulation cycles | Regular accepted/write/read | Completed error-phase accepted/write/read | AW/W/B/AR/R stall observations |
| --- | --- | --- | --- | --- |
| 1 | 6626 | 414 / 206 / 208 | 605 / 302 / 303 | 58 / 84 / 550 / 94 / 520 |
| 7 | 6719 | 414 / 206 / 208 | 605 / 302 / 303 | 73 / 116 / 522 / 76 / 520 |
| 42 | 6704 | 414 / 206 / 208 | 605 / 302 / 303 | 65 / 93 / 541 / 66 / 540 |
| 2026 | 6709 | 414 / 206 / 208 | 605 / 302 / 303 | 65 / 106 / 537 / 81 / 524 |
| 920819 | 6734 | 414 / 206 / 208 | 605 / 302 / 303 | 81 / 131 / 522 / 91 / 527 |

Every seed balances accepted addresses against completed transactions at both
checkpoints. The later reset-abort phases intentionally abandon transactions;
these are not counted as lost completions. VCS's random stream differs from
Verilator's, so full-regression cycle totals need not match the Windows record.
The workload hashes and deterministic benchmark measurements do match.

### Expected failures

Faults 1 through 7 respectively triggered `AXI_PROTOCOL_WID`, `WLAST`, `BID`,
`RID`, `RLAST`, `BRESP` and `RRESP` at their capture-side RTL assertions. Both
record-core and interface-wrapper instances reported the matching failure.
The runner requires the exact named marker, VCS's `failed at` record and its
assertion-limit termination, rejecting watchdogs, tool errors, missing monitors,
other protocol markers, timeouts and crashes. VCS returns zero for these
assertion-limit terminations; the runner validates the failure evidence rather
than treating a zero exit code as a normal-test PASS. Positive tests require
their completion marker and reject all error/assertion-failure diagnostics.

### Fixed benchmark

Latency is the upstream address handshake to the upstream final response
handshake. Throughput counts read and write bytes together; elapsed cycles also
include the unchanged driver's submission/turnaround intervals.

| Scenario | Transactions | Cycles | Mean read latency | Mean write latency | Bytes/cycle |
| --- | --- | --- | --- | --- | --- |
| single_master_1beat | 32 | 272 | 5.00 | 6.00 | 1.882353 |
| single_master_2beat | 32 | 336 | 7.00 | 8.00 | 3.047619 |
| parallel_slaves_2beat | 64 | 336 | 7.00 | 8.00 | 6.095238 |
| contended_slave_2beat | 64 | 344 | 7.00 | 8.25 | 5.953488 |

All four match `results/baseline_v1/benchmark.json` exactly. The 10 ns testbench
clock is a simulation stimulus; it is not measured hardware Fmax.

## Coverage and remaining gaps

VCS collected line, condition, toggle, FSM-transition, branch and assertion
coverage. URG reports are separated by elaborated testbench; the interconnect
report merges only five positive seed runs and the benchmark. The seven expected
failures use a separate local database and do not inflate positive coverage.
Code instrumentation selects the record DUT subtree (or the two control units);
VCS also reports assertion coverage for the wrapper and temporal TB monitors.

| Testbench report | Line | Condition | Toggle | FSM transition | Branch | Assertion |
| --- | --- | --- | --- | --- | --- | --- |
| Controls | 92.45% | 82.98% | 97.06% | 75.00% | 73.68% | N/A |
| Isolation | 83.18% | 40.00% | 35.23% | 36.11% | 54.55% | 100.00% |
| Interconnect, five seeds + benchmark | 97.73% | 86.00% | 69.95% | 77.78% | 87.88% | 100.00% |

These are hierarchical totals from `dashboard.txt`, not module-definition
averages. In the interconnect report all 26 monitored assertions have successful
attempts and zero failures; all ten temporal stability assertions have nonzero
real successes, rather than only vacuous successes. Assertion coverage does not
mean every illegal traffic pattern was exercised; seven specific violations
are demonstrated separately in their logs. There are no covergroup/cross-bin,
formal-proof or exhaustive protocol coverage results in this delivery.

Uncovered items remain visible, with no coverage exclusions added to close them:

- Tracker illegal/default-state recovery and read/write path default-state
  branches were not executed; their unreachability is not formally proved.
- The end-to-end M1 tracker simultaneous AW/AR tie branch is unvisited; the
  separate control test does exercise ties for both tracker channels.
- Tracker reserved-to-IDLE reset transitions are unvisited. Some slave-1
  DATA-to-ADDRESS reset transitions and write RESPONSE-to-ADDRESS reset
  transitions remain uncovered. All legal FSM states were visited.
- Constant unused read/write bundle fields, legal alignment/size/length bits,
  and portions of address/response encodings do not toggle in these workloads.
  Other unvisited condition combinations remain listed in `modinfo.txt`.
- Isolation deliberately covers a small set of channel states; its lower code
  coverage is not a substitute for the end-to-end report.

The archived `modinfo.txt` files contain the detailed uncovered source lines,
conditions, signal bits and FSM transitions for inspection. No 100% code
coverage or coverage closure claim is made.

## Failures diagnosed and scope not executed

Initial license-server failures were caused by sandbox network restrictions;
the identical VCS compilation succeeded with LRC network access. An initial
runner probe used runtime `finish_maxfail` without compile-time `enable_hier`;
VCS diagnosed `RA-EHNCT`. The final runner adds `enable_hier`, preserving every
assertion. Both issues are resolved; no functional RTL or testbench failure
remains. Early diagnostic logs are preserved under `environment_probes/`.

Compile warnings are limited to unused interface definitions in control and
isolation tops, plus the interconnect interface port-coercion notice. No broad
warning waiver or synthesis macro is used. Core/wrapper lockstep passes.

Not executed: standalone Verilator lint, synthesis, technology mapping, STA,
power estimation, physical design, gate-level simulation, formal verification,
full AXI3 VIP compliance or actual external endpoint integration. No failure
waveform was needed because no functional failure remained. All build products,
coverage databases and HTML reports remain local under ignored `build/`.

## Evidence

- [Final summary and exact command/return-code records](../results/lrc_simulation/run_2026-11-13/summary.json).
- [Final raw logs and URG text reports](../results/lrc_simulation/run_2026-11-13/).
- [Archived evidence SHA-256 inventory](../results/lrc_simulation/run_2026-11-13/SHA256SUMS.json).
- Local full artifacts: `build/lrc_final/`, including `.vdb` databases and URG
  HTML reports; these are deliberately excluded from Git.
- Reusable runner: `scripts/run_lrc_simulation.sh` and
  `scripts/run_lrc_simulation.py`.

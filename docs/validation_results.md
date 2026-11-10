# Functional Baseline Validation Results

Validation date: 2026-11-09 (America/Chicago).

## Environment and command

Windows x64, Python 3.12.14, portable OSS CAD Suite 2026-11-09,
Verilator 5.055 devel revision `v5.054-161-g0872abe09`, GNU make and
w64devkit GCC 16.2.0. The tool distributions are outside the repository.

Command from repository root: `python scripts/run_regression.py`.
On this Windows machine, `VERILATOR=verilator_bin.exe`, `VERILATOR_ROOT` points
to the suite's share/verilator folder, and the suite/compiler bin directories
are on PATH. The runner records full output in ignored `build/*.log`.

## Results

| Check | Result |
| --- | --- |
| RTL-only lint, -Wall with fatal warnings | PASS |
| Width/latch/multiple-driver/combinational-loop warnings | None reported |
| Control testbench build and assertion-enabled simulation | PASS |
| End-to-end testbench build and assertion-enabled simulation | PASS |
| Seeds 1, 7, 42, 2026, 920819 | All PASS |
| Balanced legal-traffic count per seed | 360 addresses = 179 writes + 181 reads |
| Master/slave/length/local-ID matrix | All 2 x 2 x 2 x 4 combinations explicitly driven for read and write |
| Channel backpressure | Nonzero stall observations on AW/W/B/AR/R in every seed |
| Invalid address tests | Seven classes, both read/write, correctly stalled |
| Invalid WID/WLAST/BID/RID/RLAST | Contained without misrouting, followed by coordinated reset |
| Pending next AW/AR during active B/R | No second slot or premature address handshake |
| Reset | Reserved AW, partial W, stalled B, intermediate/final R and clean subsequent transfer PASS |

Legal-traffic totals are measured before negative/reset-abort tests. Those tests
deliberately abandon some transactions and do not contribute to the balanced
completion assertion. One final write/read pair proves progress after reset.

| Seed | Total cycles | AW stalls | W stalls | B stalls | AR stalls | R stalls |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 3485 | 76 | 187 | 888 | 75 | 1020 |
| 7 | 3447 | 58 | 188 | 888 | 57 | 972 |
| 42 | 3466 | 61 | 190 | 888 | 76 | 978 |
| 2026 | 3458 | 47 | 204 | 888 | 79 | 970 |
| 920819 | 3460 | 58 | 217 | 888 | 80 | 934 |

Stall counts are observed VALID-and-not-READY cycles before the negative tests,
not percentages of formal coverage. Random sequences and exact counts can vary
with simulator versions. The deterministic matrix and required checks still run.

## Warnings and limits

The runner waives unused package constants, bundled channel fields and empty
optional connections. Testbench builds additionally waive mixed timescales and
blocking assignments in procedural scoreboards. RTL warnings otherwise remain
fatal. On this portable Windows toolchain a Verilator runtime header produces a
`STDOUT_FILENO` macro redefinition warning during C++ compilation; no RTL fix or
broad warning suppression is applied for it.

No VCS, Icarus, synthesis, STA, gate-level, formal or physical PPA pass is claimed.
GitHub Actions configuration is supplied; its remote result must be checked
separately. No full AXI3 compliance claim is made for this restricted subset.
Endpoint integration and PR #2 interface reconciliation remain the integration
owner's work, as detailed in read_write_design_and_integration.md.

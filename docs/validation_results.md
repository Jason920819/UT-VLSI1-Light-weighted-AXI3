# Baseline v1 Validation Record

Date: 2026-11-13 (America/Chicago). Reference: immutable tag baseline-v1.0.0.
Raw reproducible summaries: results/baseline_v1/; full local logs: ignored build/.

## Actual tools and checks

- Windows x64, Python 3.12.14, OSS CAD Suite 2026-11-09, w64devkit GCC 16.2.0.
- Verilator 5.055 devel rev v5.054-161-g0872abe09 (mod).
- Yosys 0.70+360 (git sha1 5e740962d, Release, GNU /usr/bin/x86_64-w64-mingw32-g++ 15.2.1) with slang frontend for generic synthesis.
- Strict core and correctly instantiated interface-wrapper lint: PASS.
- Control tests, wrapper lockstep, registered isolation and five seeded scoreboards: PASS.
- Seven separate expected-failure protocol assertion checks: PASS.
- Generic synthesis/check, no latch cells, zero combinational SCCs: PASS.
- Flattened netlist boundary traversal: all 766 output bits have no combinational
  dependency on external data inputs; rst_n is the only allowed primary dependency.

## Seeded transaction accounting

| Seed | Total cycles including reset/negative phases | Regular accepted addresses | Accepted addresses after completed error/concurrency tests |
| --- | --- | --- | --- |
| 1 | 6719 | 414 | 605 |
| 7 | 6695 | 414 | 605 |
| 42 | 6683 | 414 | 605 |
| 2026 | 6781 | 414 | 605 |
| 920819 | 6742 | 414 | 605 |

Each regular phase balances 414 = 206 writes + 208 reads. The error/concurrency
phase balances 605 = 302 writes + 303 reads, including 51 rejected requests and
140 additional normal transactions. Reset-abort traffic later in each test is
intentionally excluded from those balanced snapshots. The final clean write/read
proves recovery after coordinated reset, not automatic malformed-traffic recovery.

The regular tests include the full master/slave/length/ID matrix, every single-
byte strobe plus five mask patterns, all five channel stall observations, stable
payload assertions, concurrent traffic, pending-next-address capacity and six
alternating read/write ties. Error tests verify exact beats/IDs/LAST and no real-
slave offers for the rejected master's request, even during other-master traffic.

## Fixed benchmark measurements

| Scenario | Transactions | Elapsed cycles | Mean read latency (cycles) | Mean write latency (cycles) | Aggregate bytes/cycle |
| --- | --- | --- | --- | --- | --- |
| single_master_1beat | 32 | 272 | 5.00 | 6.00 | 1.882 |
| single_master_2beat | 32 | 336 | 7.00 | 8.00 | 3.048 |
| parallel_slaves_2beat | 64 | 336 | 7.00 | 8.00 | 6.095 |
| contended_slave_2beat | 64 | 344 | 7.00 | 8.25 | 5.953 |

Latency is upstream address acceptance to upstream final response. Elapsed
scenario cycles also include identical driver submission/turnaround. Throughput
counts both write and read bytes. No deliberate endpoint stalls or source gaps
are added, and benchmark slaves can supply consecutive R beats. These are four
specific workloads, not general peak-throughput or achieved-clock guarantees.

## Generic synthesis

The flattened generic netlist has 4770 cells, including 828 one-bit DFF-family
cells, and no memories or inferred latches. These counts depend on the exact
Yosys/slang version and script. They are not standard-cell area, transistor count,
physical timing or power. No technology library was loaded. See synthesis.json
for the cell breakdown, tool version, flow and source hashes.

## Reproduction and limits

Run scripts/check_syntax.py, scripts/run_regression.py and scripts/run_synthesis.py.
The regression supplies SEED plus Verilator's runtime seed option. The packed
stimulus/unpacked-port bridge supports old/current simulator task behavior.
GitHub Actions reruns regression and uploads logs; inspect the PR checks for its
current remote outcome. The checked-in measurements here describe the local run.

Unused fields/constants and empty optional connections are waived, as are
testbench-only blocking-scoreboard/mixed-timescale warnings. Width/latch/multiple-
driver/loop warnings remain fatal. The portable Windows C++ build emits runtime
header macro redefinition warnings outside RTL. No RTL suppression hides them.

This is not exhaustive formal/coverage or full AXI3 signoff. Course VCS, actual
endpoint integration, technology-mapped synthesis, STA, gate-level simulation
and physical area/power remain unverified. A 10 ns testbench clock is not Fmax.

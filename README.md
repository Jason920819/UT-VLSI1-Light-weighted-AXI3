# UT-VLSI1-Light-weighted-AXI3

Course final project: a lightweight 2-master / 2-slave AXI3 restricted-subset interconnect.

**Current status: functional baseline read/write RTL with self-checking regression.**
Decoding, retained-owner round robin, shared admission tracking and all five
channel paths are implemented. Verilator lint, compilation and assertion-enabled
simulation pass. Course-tool synthesis, timing and physical signoff remain open.

The baseline uses 32-bit addresses and 128-bit data, AW/W/B/AR/R, AXI3 WID and 4-bit AxLEN,
1/2-beat INCR bursts, backpressure and one outstanding transaction total per master.
Round-robin arbitration is confirmed. Each beat carries 16 bytes with a 16-bit
WSTRB; full-width transfers use AxSIZE=100 and 16-byte-aligned addresses.
Additional engineering choices are explicitly marked **Proposed** for team review.
The existing docs are the project specification source; there is no separate proposal.

## Reading order

1. [Specifications](docs/specifications.md): supported traffic and pending choices.
2. [Architecture](docs/architecture.md): ownership and transaction lifecycle.
3. [Interfaces](docs/interfaces.md): ports, channel fields and control signals.
4. [Task distribution](docs/task_distribution.md): proposed module ownership.
5. [Verification plan](docs/verification_plan.md): current checks and future tests.
6. [Read/write integration guide](docs/read_write_design_and_integration.md):
   cycle examples, FSMs, wiring tables, assumptions and PR #2 compatibility.
7. [Validation results](docs/validation_results.md): actual tools and test outcomes.

## RTL and checks

Compile from the repository root in the order listed in `rtl/files.f`. The package
must precede every module. Ports use packed channel records in unpacked arrays
indexed `[0:1]`. Simulation-only master/slave models are in `tb/`.

```sh
# Requires Verilator 5.x, GNU make and a C++20 compiler on PATH.
python3 scripts/run_regression.py
# Optional independent static interface check:
python3 -m pip install pyslang==12.1.0
python3 scripts/check_syntax.py
```

The regression performs fatal-warning RTL lint, builds two testbenches and runs
directed control tests plus five end-to-end seeds. Failures return a nonzero exit
status. Logs/builds stay in ignored `build/`; GitHub Actions uses the same runner.
The optional syntax checker also verifies hierarchy, record widths and English-only
source/doc text. See the integration guide for assumptions and unsupported traffic.

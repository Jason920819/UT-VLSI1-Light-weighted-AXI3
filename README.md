# UT-VLSI1-Light-weighted-AXI3

Course final project: a lightweight 2-master / 2-slave AXI3 restricted-subset interconnect.

**Current status: interface baseline and inert RTL skeletons only.** No arbitration,
tracking, decoding or traffic forwarding is implemented. READY and VALID outputs
are tied low, so this revision cannot complete a transaction. Compilation is not
functional verification, synthesis readiness or an AXI compliance claim.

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

## RTL and checks

Compile from the repository root in the order listed in `rtl/files.f`. The package
must precede every module. Ports use packed channel records in unpacked arrays
indexed `[0:1]`; no external master or slave models are included.

```sh
python -m pip install pyslang==12.1.0
python scripts/check_syntax.py
# Optional when Verilator is installed; inert stubs intentionally have unused signals.
verilator --lint-only -Wno-fatal --top-module axi_interconnect_top -f rtl/files.f
```

The Python check performs syntax/semantic elaboration, verifies the declared top
and all 11 descendant instances and rejects CJK characters in project source/docs.
No functional test pass is claimed. Replace inert assignments when implementing
each leaf; preserve the channel and admission contracts during integration.

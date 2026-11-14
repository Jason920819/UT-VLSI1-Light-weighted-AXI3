# AXI3 Baseline v1 Delivery Report

Date: 2026-11-13. Frozen design reference: `baseline-v1.0.0`.
This report covers the delivered circuit, architecture, functionality,
validation, remaining work, and comparison with future optimized designs.

## 1. Project purpose and architecture

This project is a switch connecting two AXI masters to two slaves. Masters
can be CPUs or DMA engines; slaves can be memories or peripherals. The fabric
routes requests, arbitrates ownership, transfers data and returns responses.
External processors, DMA engines and memory macros are not implemented here.

```text
Master 0 --+                              +-- Slave 0
           +-- AXI3 interface wrapper ----+
Master 1 --+          |                   +-- Slave 1
                 registered core
                   |-- shared tracker: one total read or write per master
                   |-- read path: AR storage, arbitration, R storage, errors
                   `-- write path: AW storage, arbitration, W/B storage, errors
```

The external API uses the five-channel `axi3_if`. Internally, packed records
support synthesis and explicit field wiring. `axi_interconnect_if_top` is the
interface wrapper; `axi_interconnect_top` is the equivalent record-based core
and fixed synthesis/comparison top. Their outputs are checked in lockstep.

## 2. Delivered implementation

- Fixed 32-bit addresses, 128-bit data, and 2/3-bit master/slave IDs.
- Functional AW/W/B/AR/R forwarding, VALID/READY backpressure, ID extension,
  response checking and routing.
- Successful 1/2-beat INCR bursts, 16 bytes per beat, with 16-byte alignment.
- All 16 WSTRB byte lanes, including zero, full, single-byte, alternating and
  sparse masks.
- One total read or write transaction per master, and separate read/write slots
  at each slave.
- Fair alternating read/write admission when both directions remain requested.
- Independent per-slave/direction round-robin arbitration between masters.
- Registered address, W, R and B storage; external data inputs do not directly
  drive external outputs through combinational paths.
- DECERR for unmapped starts, and SLVERR for mapped requests outside the subset.
- Complete error transactions, including all declared beats, without accessing
  a real slave.
- Protocol assertions, regression, deterministic benchmarks, generic synthesis
  checks and comparison tooling. RTL comments and project documents are English.

## 3. Read operation

The tracker reserves a read direction before accepting and storing AR. A legal
saved address requests the selected slave's read slot, then is forwarded to
that slave. Returned R data first enters a one-beat register and is delivered
to the master on a later edge.

When the master stalls, payload and VALID remain stable. A full register stops
further slave data. Even after the slave supplies its final beat, ownership is
retained until the master accepts that final R beat.

## 4. Write operation

The fabric captures AW, acquires the selected slave's write slot and waits for
downstream AW acceptance before accepting normal W traffic. Each W beat enters
a one-beat register before forwarding. WID must match the saved AWID, and WLAST
must match the declared length. After the slave accepts the final W beat, the
fabric captures B and later delivers it upstream.

Only the upstream B handshake completes the transaction. Finishing W does not
free the master or slave slot. W can be offered early, but the master must hold
it until WREADY and must produce AW independently of WREADY.

Real slaves must be able to accept AW before seeing downstream WVALID. A slave
that requires WVALID before asserting AWREADY needs an adapter or independent
AW/W forwarding extension. The conservative AW-first baseline does not claim
support for every AXI-permitted channel dependency.

## 5. IDs, addressing and errors

M0 local ID 10 becomes slave ID 010; M1 local ID 10 becomes 110. Responses are
checked against the full saved ID before stripping the master prefix. Routing
uses retained ownership rather than trusting an unchecked response ID.

S0 covers `0x00000000-0x0000FFFF`; S1 covers `0x00010000-0x0001FFFF`. Absolute
addresses are preserved. Successful bursts cannot cross a 4 KiB page or window.

Read errors return exactly AxLEN+1 beats of zero data, with RLAST only on the
final beat. Write errors consume AxLEN+1 W beats before returning one B. Errors
do not occupy a real slave slot. Five-bit counters complete declared 1..16-beat
AXI3 error transactions even though successful bursts are restricted to 1/2 beats.

Rejected addresses differ from malformed endpoints. Wrong WID/LAST, slave
ID/LAST or EXOKAY triggers simulation assertions. Bad captured traffic is
contained in hardware and requires coordinated reset; no automatic repair is
promised.

## 6. Validation performed

Verilator lint, compilation and assertion-enabled simulation pass for five
seeds. Checks cover all master/slave/length/local-ID combinations, independent
memory scoreboards, all byte lanes, all five channel stalls, concurrent traffic,
contention, pending next addresses, fairness, address boundaries and reset.

Each seed completes 414 regular transactions: 206 writes and 208 reads. After
error/concurrency tests, 605 transactions balance: 302 writes and 303 reads.
Intentional reset-abort traffic is excluded from those balanced snapshots.
Seven separate negative runs trigger their specified protocol assertions; these
are expected-failure checks, not automatic-recovery tests.

The interface wrapper matches the record core. Between-edge isolation passes
176 input perturbations. Yosys/slang generic synthesis reports no latches,
combinational loops or structural errors. Traversal of all 766 output bits finds
no direct external data-input dependency; reset is the only allowed dependency.
The result contains 4770 generic cells, including 828 one-bit DFF-family cells.
These are not technology-mapped area, achieved frequency or power figures.

## 7. Fixed comparison measurements

| Scenario | Transactions | Elapsed cycles | Mean read latency | Mean write latency | Aggregate bytes/cycle |
| --- | --- | --- | --- | --- | --- |
| single_master_1beat | 32 | 272 | 5.00 | 6.00 | 1.882 |
| single_master_2beat | 32 | 336 | 7.00 | 8.00 | 3.048 |
| parallel_slaves_2beat | 64 | 336 | 7.00 | 8.00 | 6.095 |
| contended_slave_2beat | 64 | 344 | 7.00 | 8.25 | 5.953 |

Latencies are cycles from upstream address handshake to final upstream response.
Elapsed scenario cycles also include fixed driver submission/turnaround. Bytes
sum both reads and writes. Benchmark slaves can supply consecutive data without
deliberate stalls. These are workload-specific results, not universal peaks.
The 10 ns simulation clock is not proof of an achieved 100 MHz hardware clock.

## 8. Why this is a conservative baseline

Each beat register has one entry and must drain before accepting new data on a
later edge. There is no simultaneous pop/refill, fall-through, speculative
bypass, deeper FIFO or multiple-outstanding optimization. A register can advance
at most one beat every two clocks. Admission and arbitration retain completion
bubbles as explicit optimization targets.

Normal synthesis logic simplification remains enabled. Both versions must use
the same synthesis settings; deliberately weakening the baseline flow would
produce a misleading improvement.

## 9. Preservation and comparison

Keep `baseline-v1.0.0` fixed. Create optimization branches from it rather than
moving the tag. `results/baseline_v1/` preserves configuration, tools, source and
workload hashes, validation summaries, benchmark and generic synthesis records.

```sh
git switch -c optimization/one-change baseline-v1.0.0
python3 scripts/run_regression.py
python3 scripts/run_synthesis.py
python3 scripts/compare_results.py
```

The comparison tool verifies matching workload, tool and transaction counts
before calculating differences. When tools or machines change, rerun the frozen
reference and candidate in the same environment. Real PPA additionally fixes
library, corner, clock constraints, loads, floorplan, flow settings and activity.
Removing features or narrowing data is not a same-function optimization.

## 10. Remaining work and improvement opportunities

The fabric has no unfinished RTL skeleton. Actual project endpoints still need
integration, including full-AXI sideband adapters and shared reset. Course VCS,
technology-mapped synthesis, STA, gate-level and physical PPA remain future work.
Formal proof and complete coverage signoff have not been performed. Unmeasured
figures are intentionally not replaced by estimates.

Useful next experiments include removing beat-buffer bubbles, reducing admission
and arbitration gaps, sharing mutually exclusive control storage, and improving
mux/pipeline structure using synthesis/timing evidence. Change one feature at a
time while retaining the same functionality and tests. Longer successful bursts,
multiple outstanding, interleaving, exclusives and CDC are separate extensions.

Do not stack the alternative PR #2 architecture and old PR #3 directly onto this
baseline. See [the integration guide](read_write_design_and_integration.md) for
wiring and cycle rules, and [comparison rules](baseline_comparison.md) for
experiments. Future correctness changes require a separately documented patch
version. See
[release notes](baseline_release_notes.md) for the owner-authorized delivery
document alignment and preserved historical identities.

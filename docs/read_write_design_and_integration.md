# Baseline Read/Write Design and Integration Guide

## Delivered scope and authority

This revision implements functional RTL, not skeletons, for the main-branch
packed-record interface. It includes the read and write paths, the previously
inert decoder, retained-owner round-robin arbiter and shared master tracker.
The existing top connects all modules without an external port change.
Every new SystemVerilog file contains English comments explaining its behavior.

The design implements two masters, two slaves, 32-bit addresses, confirmed
128-bit data and round-robin arbitration, five AXI3 channels, WID, 1/2-beat
INCR bursts and VALID/READY backpressure. One master has at most one read OR
write transaction reserved/active in total. Each slave has one read slot and
one write slot, allowing different masters to read and write the same slave.

The policies previously marked Proposed in `specifications.md` are implemented
as engineering assumptions, not silently promoted to team-approved decisions:

| Assumption | Implemented behavior |
| --- | --- |
| IDs | 2-bit local IDs; 3-bit slave IDs `{physical_master, local_id}` |
| Address map | S0: 0x00000000-0x0000FFFF; S1: 0x00010000-0x0001FFFF |
| Transfer size | AxSIZE=100, 16-byte alignment, stride 16 bytes |
| Bursts | AxLEN=0/1, AxBURST=01; all bytes in one window and one 4 KiB page |
| Write bytes | All 16 WSTRB bits supported, including sparse/all-zero masks |
| Admission | AW wins an idle AW/AR tie; reservations never change direction |
| Timing | No payload FIFO; registered admission and slot ownership |
| Ordering | AW must handshake before any W beat; no write interleaving |
| Reset | Single clock, synchronous active-low reset, endpoints reset together |
| Unsupported requests | Stall, no slave offer, no synthetic DECERR |
| Omitted sidebands | External adapters supply LOCK=00, CACHE=0000, PROT=000 |

### Relationship to earlier branches and PRs

Development started from main commit
`e7425714eafa1922f4dc71025da8eb1e64728828`, which contains the interface baseline
from PR #1 (`feature/axi3-baseline-interfaces`). PR #2 (`structure_rework`, reviewed
at `eaba13bc858bc422128fa7cadbec0f4a7a146121`) is an open alternative architecture.
It changes the package to 4-bit master/5-bit slave IDs, introduces
`axi3_intf` channels/sidebands, endpoint/sequencer modules and a different top.
It also declares a 16-beat maximum. Those are incompatible API changes relative
to main and are not merged or overwritten here.

This PR targets main. Do not merge PR #2 afterward without resolving package,
top and `rtl/files.f` conflicts. The integration owner must choose one public
interface. To reuse this implementation behind PR #2, first agree on ID width,
burst restrictions, sideband policy, reset naming and endpoint buffering. Add
an explicit record/interface adapter or port the paths, then run the regression
against that wrapper. Do not compile both versions of `axi_interconnect_top`
or both packages, or connect a 4-bit ID into a 2-bit field by truncation.
PR #2's full-burst endpoint/sequencer architecture needs its own admission and
buffer ownership review; this baseline is a streaming fabric.

## Ports and dependency order

Compile from the repository root using `-f rtl/files.f`:

1. `rtl/common/axi3_pkg.sv`: packed payloads and constants.
2. `rtl/common/axi_addr_decoder.sv`: combinational window selection.
3. `rtl/common/axi_arbiter.sv`: registered per-slot round robin.
4. `rtl/common/axi_master_tracker.sv`: shared read/write admission.
5. `rtl/read/axi_read_path.sv`: AR/R switching and read count.
6. `rtl/write/axi_write_path.sv`: AW/W/B switching and write count.
7. `rtl/axi_interconnect_top.sv`: explicit channel wiring.

There are 11 descendant module instances: tracker, two paths, four decoders and
four arbiters. No endpoint sequencer, RAM or AXI master generator belongs in the
synthesizable fabric. The two testbenches are simulation-only and not in files.f.

| Top port | Fabric direction | Shape | Connect to |
| --- | --- | --- | --- |
| clk | input | logic | Shared endpoint/fabric clock |
| rst_n | input | logic | Synchronous active-low reset for every endpoint |
| m_req_i | input | m_req_t [0:1] | Master request outputs, indexed by physical master |
| m_rsp_o | output | m_rsp_t [0:1] | Master response inputs, same physical index |
| s_req_o | output | s_req_t [0:1] | Slave request inputs, indexed by decoded slave |
| s_rsp_i | input | s_rsp_t [0:1] | Slave response outputs, same physical index |

Unpacked arrays are ascending `[0:1]`. Packed vectors descend. Do not reverse
physical master order to match a transaction ID. For example, M1 with local ID
00 produces downstream ID 100 and returns local ID 00 to M1.

| Channel | Master-side source -> fabric | Fabric -> master | Fabric -> slave | Slave -> fabric |
| --- | --- | --- | --- | --- |
| AW | m_req_i[m].aw, .awvalid | m_rsp_o[m].awready | s_req_o[s].aw, .awvalid | s_rsp_i[s].awready |
| W | m_req_i[m].w, .wvalid | m_rsp_o[m].wready | s_req_o[s].w, .wvalid | s_rsp_i[s].wready |
| B | m_req_i[m].bready | m_rsp_o[m].b, .bvalid | s_req_o[s].bready | s_rsp_i[s].b, .bvalid |
| AR | m_req_i[m].ar, .arvalid | m_rsp_o[m].arready | s_req_o[s].ar, .arvalid | s_rsp_i[s].arready |
| R | m_req_i[m].rready | m_rsp_o[m].r, .rvalid | s_req_o[s].rready | s_rsp_i[s].r, .rvalid |

Address payload: `{id, addr[31:0], len[3:0], size[2:0], burst[1:0]}`.
W payload: `{id, data[127:0], strb[15:0], last}`.
B payload: `{id, resp[1:0]}`. R payload: `{id, data[127:0], resp[1:0], last}`.
Master ID is 2 bits and slave ID is 3 bits in these payloads.
Record widths remain m_req=238, m_rsp=142, s_req=241, s_rsp=144 bits.

Example integration:

```systemverilog
// Allocate arrays in the documented physical order; drive each record once.
axi3_pkg::m_req_t master_requests [0:1];
axi3_pkg::m_rsp_t master_responses [0:1];
axi3_pkg::s_req_t slave_requests [0:1];
axi3_pkg::s_rsp_t slave_responses [0:1];
axi_interconnect_top u_fabric (
  .clk(clk), .rst_n(rst_n),
  .m_req_i(master_requests), .m_rsp_o(master_responses),
  .s_req_o(slave_requests), .s_rsp_i(slave_responses)
);
```

| Internal connection | Source -> destination | Meaning |
| --- | --- | --- |
| aw_request/ar_request | Top raw master VALID -> tracker | Request to reserve a direction, not a handshake |
| aw_allow/ar_allow | Tracker -> corresponding path | Registered direction reservation |
| aw_accept/ar_accept | Path -> tracker | Combinational address handshake event for physical master |
| write_done/read_done | Path -> tracker | Combinational B/final R handshake event for physical master |
| request[s][m] | Path qualification -> arbiter s | VALID AND allow AND legal AND decoded target AND no existing slot for this master |
| owner/owned | Arbiter -> path | Sticky master index and occupied-slot indication |
| release_slot[s] | Path -> arbiter s | Same edge as the owning master's final response transfer |
| busy | Tracker -> top internal signal | Reserved or active; no new external port |

Never tie both allow inputs high to bypass the tracker during system integration.
Do not register the accept/done signals again: all participants must observe
the same handshake edge. Each path zeros unrelated bundle fields. The top copies
read and write fields individually; do not create multiple drivers or OR whole
records together.

## State and cycle behavior

All state changes occur at rising edges. A transfer is VALID && READY && rst_n.
Combinational outputs are gated off during reset; state clears when reset is
sampled low. The source of every channel must assert VALID without waiting for
READY and retain VALID and all payload fields until the handshake.

### Shared tracker

Each master independently follows:

```text
IDLE -> WRITE_RESERVED -> WRITE_ACTIVE -> IDLE
    \-> READ_RESERVED  -> READ_ACTIVE  -> IDLE
```

In IDLE, raw AWVALID reserves write; otherwise ARVALID reserves read. Both
allow outputs are low before the reservation. The selected allow remains high
in RESERVED and ACTIVE. Address accept changes RESERVED to ACTIVE; the matching
final response changes ACTIVE to IDLE. No new request is selected on that final
response edge. busy is high in every non-IDLE state.

A source may assert ARVALID and AWVALID together. Only AW can progress first.
AR must remain stable until the write finishes and its subsequent read is
accepted. Conversely, AW arriving after a read reservation cannot preempt it,
even if ARREADY is low. An illegal AW wins a tie and can block that master's
read forever; the legal-input-only assumption is deliberate.

### Slot arbitration

There are four independent instances: S0 read, S1 read, S0 write and S1 write.
Each stores owner, owner-valid and next-preferred-master. Reset clears ownership
and prefers M0. While idle, the preferred eligible requester wins; if absent,
the other requester wins. Ownership is registered before exposing downstream
address VALID. Once held, it ignores changing contenders until release.

Completion clears ownership and sets preference to the opposite of the served
owner, including single-contender service. Address acceptance, intermediate data,
stalls and idle cycles do not rotate preference. No release-edge regrant is
performed. With both contenders eligible and eventual completion, service
alternates. There is no bounded cycle latency under indefinite endpoint stalls.

### Read path FSM

Each slave's `phase_q` starts in ADDRESS. The arbiter's `owned` bit distinguishes
an idle slot from a reserved slot waiting for ARREADY. DATA means a read address
has been accepted and R beats are outstanding. The shared enum's RESPONSE value
is unused in normal read operation.

| Phase | Action | Transition |
| --- | --- | --- |
| ADDRESS, not owned | Form eligible arbitration requests; emit nothing | Arbiter registers an owner |
| ADDRESS, owned | Forward that owner's AR payload and VALID; mirror slave ARREADY | AR handshake -> save local ID, remaining=ARLEN+1, DATA |
| DATA | Route matching slave R to saved owner; propagate master RREADY | Each R handshake decrements remaining |
| DATA, final beat | Require RLAST=1 with remaining=1 | Final handshake -> ADDRESS, arbiter release and read_done |

Before each R offer, compare the entire extended RID against saved owner/ID and
check RLAST equals `(remaining == 1)`. Invalid ID/LAST is contained by deasserting
RVALID upstream and RREADY downstream; it never routes to the master named by
an incorrect RID. No promised recovery exists for malformed slave traffic.
Local RID, all 128 data bits, RESP and LAST pass unchanged after prefix removal.

For a two-beat read, remaining starts at 2. The first accepted non-last beat
makes it 1; the accepted last beat makes it 0 and releases the slot. During any
R stall it stays unchanged. The fabric does not generate incremented addresses:
the slave receives the start/length and implements the INCR access itself.

### Write path FSM

| Phase | Action | Transition |
| --- | --- | --- |
| ADDRESS, not owned | Request the decoded slave arbiter | Arbiter registers an owner |
| ADDRESS, owned | Forward AW and mirror AWREADY; hold WREADY low | AW handshake -> save ID, remaining=AWLEN+1, DATA |
| DATA | Forward only owning master's legal W beat; mirror WREADY | Accepted beat decrements remaining |
| DATA, final beat | WLAST must be 1 and remaining=1 | Final W handshake -> RESPONSE |
| RESPONSE | Route matching BID/BRESP to saved owner; propagate BREADY | B handshake -> ADDRESS, release and write_done |

WID must match saved AWID; WLAST must equal `(remaining == 1)`. A bad W beat
does not assert slave WVALID or master WREADY. Arbitrary WSTRB is forwarded
without reinterpretation: byte k controls DATA[8*k +: 8], including upper lanes.
The fabric never merges bytes; the receiving slave applies the mask.

W may be presented before AW. It stays stalled until AW is accepted. W can also
arrive long after AW or have gaps between beats. The master must independently
present AW; waiting for WREADY before asserting AW would deadlock. The final W
handshake ends the data phase but does not free either master or write slot.
B is eligible only in RESPONSE with the correct full extended BID. A same-edge
slave B offer on the final W edge is accepted no earlier than the following
cycle, so the slave must hold BVALID until BREADY.

### Earliest no-stall example

E0 is the edge where an idle tracker first samples address VALID. Outputs in a
row describe the following cycle. Endpoint READY is assumed high throughout.

| Edge | Read | Two-beat write |
| --- | --- | --- |
| E0 | Tracker reserves read | Tracker reserves write |
| E1 | Arbiter registers read owner; ARVALID becomes visible | Arbiter registers write owner; AWVALID becomes visible |
| E2 | AR handshakes at both boundaries; DATA starts | AW handshakes at both boundaries; DATA starts, W can now flow |
| E3 | First R can handshake if slave already offers it | First W can handshake |
| E4 | Final R can handshake; release owner/tracker | Final W can handshake; RESPONSE starts |
| E5 | A pending next request can be reserved | B can handshake; release owner/tracker |
| E6 | Its slot can be acquired if available | A pending next request can be reserved |

These are earliest edges, not a latency guarantee. A single-beat write can enter
RESPONSE at E3 and accept B at E4. A slave that generates RVALID only after
ARREADY will add its own latency. Responses never bypass accepted address state.
No master address handshake occurs on a prior transaction's completion edge.

## Backpressure, IDs, legality and reset

There is no payload queue, so upstream/downstream address and data transfers are
coupled on the same edge. Registered reservation and owner make a selected source
stable before any downstream offer. Address VALID does not depend on READY.
Write VALID depends on the source VALID and legal ID/LAST, never WREADY. Response
VALID depends on slave VALID, phase and matching metadata, never master READY.
READY propagates in the reverse direction. Endpoint designs must avoid creating
combinational loops across these transparent channels.

The path saves local ID and beat count at address acceptance. Routing always
uses physical owner; AWID/ARID/WID gain its one-bit prefix and BID/RID lose it.
Two masters may use the same local ID without collision. Different direction
slots are independent, but a single master never owns two transactions because
the shared tracker admits only one direction. OKAY, SLVERR and DECERR pass through;
the fabric does not generate errors. EXOKAY/exclusive semantics are unsupported.

Allow intentionally stays high in ACTIVE. Each path therefore also computes
`master_owned` from both of its arbiter owner registers and excludes that master
from new arbitration requests while either slot is owned. This prevents a queued
next address targeting the other slave from acquiring a second slot. The current
owned address offer does not depend on this eligibility signal, so it stays
stable through address backpressure. Directed tests hold the next AW/AR VALID
to the other slave during stalled B/R and check that it is accepted only after
completion and a fresh tracker reservation.

The decoder checks the start window. Each path also checks len <= 1, size=100,
burst=01 and addr[3:0]=0. For these aligned 16-byte bursts, a two-beat start at
page offset FF0 is the only page-crossing case; rejecting it also prevents a
64 KiB window crossing. A one-beat FF0 and a two-beat FE0 are legal. No mapped
legal burst can overflow 32 bits. Absolute addresses are not rebased.

Unmapped/unsupported requests receive no address handshake and cause no slave
offer. They can retain a master reservation indefinitely. Bad WID/WLAST or
RID/RLAST/BID similarly stalls the offending phase without synthetic completion.
These containment checks are not an error-recovery protocol or a formal AXI
compliance monitor. An upstream source/slave that changes stalled payload breaks
the endpoint contract; the fabric has no queue to repair such behavior.

Hold rst_n low across at least one rising edge, and reset all endpoint state
together. Reset clears tracker reservations, owner-valid, round-robin preference,
path phases, saved IDs and remaining counts. Every fabric VALID/READY and event
is low while reset is asserted. Outstanding transactions are abandoned, not
completed. External memory contents are the slave's reset policy, not fabric state.

## Verification and reproduction

Run from the repository root:

```sh
python3 scripts/run_regression.py
```

Requirements: Python 3.9+, Verilator 5.x supporting `--binary --timing --assert`,
GNU make and a C++20-capable compiler. The command performs fatal-warning RTL
lint, builds both testbenches with assertions enabled and runs controls plus
end-to-end seeds 1, 7, 42, 2026 and 920819. It exits nonzero on build failures,
assertions, scoreboard errors, watchdog expiration or missing PASS. Artifacts
and per-run logs go to ignored `build/`. GitHub Actions runs the same command.

On Windows a portable Verilator binary can be selected using `VERILATOR`; set
`VERILATOR_ROOT` to its `share/verilator` folder and put that suite's bin/lib and
a modern compiler/make on PATH. This development used OSS CAD Suite 2026-11-09
(Verilator 5.055 devel, revision v5.054-161-g0872abe09) with w64devkit GCC 16.2.0.
No downloaded tool distribution is committed to the repository.

The complete regression also passes on Ubuntu 24.04 with Verilator 5.020 in
GitHub Actions. A packed testbench stimulus vector is explicitly wired into the
unpacked DUT ports to support older simulator task-update behavior. The runner
sets both `+SEED` and `+verilator+seed+` so old and current versions vary traffic.
See validation_results.md for the recorded cross-platform outcome.

`tb_axi_controls.sv` checks retained grants, reset preference, repeated contention
alternation, single-requester fallback, completion bubbles, sticky direction
reservation, AW-first ties and late-AW non-preemption.

`tb_axi_interconnect.sv` has two independent master drivers, two slave models,
separate model/expected memories, full 128-bit read comparisons and masked-byte
updates. Tests include all master/slave/1-or-2-beat/local-ID combinations,
concurrent traffic, same-slave contention, concurrent same-slave read/write,
W before and after AW, data gaps, B/R backpressure, OKAY/SLVERR/DECERR routing,
all five channel stall counters, page/window boundaries and seven invalid
address classes in both directions. Temporal assertions check downstream
AW/AR/W and upstream B/R stability throughout stalls. Independent transaction
accounting rejects duplicate acceptance, overlapping read/write and unexpected
completion. A watchdog prevents silent hangs.

Separate negative cases check wrong WID/WLAST, BID prefix, RID prefix and RLAST
containment, then reset. Reset is exercised on reserved/stalled AW, partial W,
stalled B, intermediate R and final R. Sources intentionally violating the
contract are not included in the legal-traffic scoreboard completion count.

These are functional simulation checks, not exhaustive formal coverage. The
broader `verification_plan.md` remains a signoff checklist. VCS, Icarus, synthesis,
STA, gate-level simulation, CDC analysis and physical PPA are not claimed here.
The portable compiler emits a Verilator runtime header macro redefinition warning
on Windows; this is outside RTL. No width, latch, multiple-driver or combinational
loop warning is waived. Unused channel/constant warnings are selectively disabled
for split bundled paths; testbench-only blocking-scoreboard/timescale warnings are waived
in the runner, with no warning suppression embedded in RTL.

## Handoff checklist for the integration owner

1. Review the assumptions above and choose the main record API or PR #2's API
   before merging competing architectural changes. Do not directly replace
   this package with the PR #2 package.
2. Compile files.f in order; instantiate the existing top once. Connect physical
   M0/M1 and S0/S1 using the port/channel tables. Preserve 128-bit data, all 16
   strobe bits, ID widths and `[0:1]` indexing.
3. Ensure masters produce only legal aligned 1/2-beat INCR requests and hold all
   VALID payloads while stalled. WID must equal accepted AWID. Permit WREADY to
   remain low until AW; do not make AWVALID dependent on WREADY.
4. Ensure slaves support absolute addresses, increment by 16 bytes, echo all
   three ID bits and generate exactly len+1 R beats, correct LAST and B only
   after all W beats. Hold B/R under backpressure. Supply omitted adapter
   sideband constants only if full AXI3 endpoints require them.
5. Keep the shared tracker and all four arbiter instances. Retain simultaneous
   read/write capacity at each slave and one total transaction per master.
6. Run the regression locally and in CI. Replace the testbench slave models with
   real endpoint wrappers and rerun the same boundary/ID/mask/backpressure tests.
   Reset both endpoints and fabric together during any in-flight-reset test.
7. On the course environment, run VCS and synthesis with the actual library,
   clock/reset constraints, timing reports and PPA flow. Review combinational
   READY paths for timing. No timing-closure or area/power target is inferred
   from a functional PASS.
8. Deliver the PR, this document and the checked-in validation summary. Remaining
   work is endpoint/adaptor integration, Proposed-policy team review, PR #2
   reconciliation and course-tool signoff; no read/write FSM placeholder remains.

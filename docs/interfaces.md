# Module Interface Specifications

Status: implemented baseline ports, unchanged from main's declarations, with
Proposed policies in specifications.md implemented as documented assumptions.

## Types and external signals

`rtl/common/axi3_pkg.sv` is the single definition of widths and packed records.
`m` types carry 2-bit local IDs; `s` types carry 3-bit extended IDs (Proposed).
All vectors have descending packed bit indices. Boundary arrays use ascending
unpacked `[0:1]`, where index is the physical master or slave, not a transaction ID.

| Address payload m_a_t / s_a_t | Width | Applies to |
| --- | --- | --- |
| id | 2 / 3 | AWID, ARID |
| addr | 32 | AWADDR, ARADDR |
| len | 4 | AWLEN, ARLEN; beats minus one |
| size | 3 | AWSIZE, ARSIZE; 100 only (16 bytes) |
| burst | 2 | AWBURST, ARBURST; 01 only |

| Payload type | Fields and widths |
| --- | --- |
| m_w_t / s_w_t | id:2/3 (WID), data:128, strb:16, last:1 |
| m_b_t / s_b_t | id:2/3 (BID), resp:2 |
| m_r_t / s_r_t | id:2/3 (RID), data:128, resp:2, last:1 |

| Request bundle m_req_t / s_req_t | Response bundle m_rsp_t / s_rsp_t |
| --- | --- |
| aw: address payload, awvalid:1 | awready:1 |
| w: write payload, wvalid:1 | wready:1 |
| bready:1 | b: response payload, bvalid:1 |
| ar: address payload, arvalid:1 | arready:1 |
| rready:1 | r: read payload, rvalid:1 |

For example `m_req_i[0].aw.id` is M0 AWID and `s_rsp_i[1].rvalid` is S1 RVALID.
WSTRB lane k controls DATA[8*k +: 8], for k=0..15, including sparse masks.
These declarations cover every supported AW/W/B/AR/R signal; there are no hidden
sidebands. No full AXI3 interface/modport adapter is supplied.

## axi_interconnect_top

| Port | Direction | Type / shape | Meaning |
| --- | --- | --- | --- |
| clk, rst_n | input | logic each | Shared clock, synchronous active-low reset |
| m_req_i | input | m_req_t [0:1] | Requests from two masters |
| m_rsp_o | output | m_rsp_t [0:1] | Responses to two masters |
| s_req_o | output | s_req_t [0:1] | Requests to two slaves |
| s_rsp_i | input | s_rsp_t [0:1] | Responses from two slaves |

No debug ports are exported. Shared busy is internal and is not an AXI signal.

## axi_read_path / axi_write_path

Both paths have the same clk, rst_n, m_req_i, m_rsp_o, s_req_o and s_rsp_i
types/directions as top. Each sees full incoming records but owns only its channels.

| Path | Additional port | Direction / width | Meaning |
| --- | --- | --- | --- |
| Read | ar_allow_i | input [1:0] | Sticky per-master read reservation |
| Read | ar_accept_o | output [1:0] | Master AR handshake pulse |
| Read | read_done_o | output [1:0] | Master final R handshake pulse |
| Write | aw_allow_i | input [1:0] | Sticky per-master write reservation |
| Write | aw_accept_o | output [1:0] | Master AW handshake pulse |
| Write | write_done_o | output [1:0] | Master B handshake pulse |

Read drives only arready/r/rvalid in master responses and ar/arvalid/rready in
slave requests. Write drives awready/wready/b/bvalid and aw/awvalid/w/wvalid/bready.
All other fields are zero. The top copies the owned fields explicitly.

For master m: aw_accept[m] = m_req[m].awvalid && m_rsp[m].awready;
ar_accept[m] = m_req[m].arvalid && m_rsp[m].arready;
write_done[m] = m_rsp[m].bvalid && m_req[m].bready;
read_done[m] = m_rsp[m].rvalid && m_req[m].rready && m_rsp[m].r.last.
All are qualified by rst_n. Pulses are combinational descriptions of the current
edge's handshake, sampled by tracker and path state together; do not delay done
by a cycle relative to arbiter release. No response is legal before acceptance.

## axi_master_tracker

| Ports | Direction / width | Contract |
| --- | --- | --- |
| clk, rst_n | input logic each | Shared clock/reset |
| aw_request_i, ar_request_i | input [1:0] each | Raw master AWVALID/ARVALID |
| aw_accept_i, ar_accept_i | input [1:0] each | Matching path address handshake |
| write_done_i, read_done_i | input [1:0] each | Matching final response handshake |
| aw_allow_o, ar_allow_o | output [1:0] each | Registered reservation, at most one direction per master |
| busy_o | output [1:0] | Reserved or active; not an acceptance count |

Reserve independently of downstream READY and before any downstream address
VALID. AW wins an idle tie. Hold direction until done even if address is stalled;
never retract a downstream offer when a later request arrives. accept transitions
reserved to active; done returns active to idle. No same-edge refill. Under legal
traffic a reserved source cannot withdraw VALID before acceptance. A master may
wait indefinitely if its reserved request is illegal or endpoint progress stops.

## axi_addr_decoder

| Port | Direction / width | Contract |
| --- | --- | --- |
| addr_i | input [31:0] | Absolute start address |
| select_o | output [1:0] | One-hot slave select; zero for no hit |
| hit_o | output logic | True exactly when a window matches |

Combinational intended behavior, no clock/reset. Decoder alone checks the window;
each path checks AxLEN/SIZE/BURST, 16-byte alignment and whole-burst boundaries
separately. SIZE_FULL=100, beat stride=16 bytes; bursts carry 16 or 32 bytes.

## axi_arbiter

One instance per slave per direction, owned by its path.

| Port | Direction / width | Contract |
| --- | --- | --- |
| clk, rst_n | input logic each | Shared clock/reset |
| request_i | input [1:0] | Eligible master bits for this slave/direction |
| release_i | input logic | Owning master's B or final R handshake |
| grant_o | output [1:0] | Registered one-hot owner, zero while idle |
| owner_o | output logic | Master index; ignore without owner_valid_o |
| owner_valid_o | output logic | Slot reserved, including pre-address phase |

Round robin is confirmed; its detailed lifecycle policy is Proposed. Each
instance retains an independent next-owner bit, reset to M0. When idle, register
the preferred master if eligible, otherwise the other eligible master. With no
requests keep the pointer. While owned, ignore new contenders; grant[owner] stays
high even when request drops after address acceptance. On release && owner_valid,
clear ownership and set next-owner to the opposite of the completed owner, even
if only one master requested. An idle release does nothing. Do not rotate on AW/AR
acceptance, W beats or intermediate R beats; do not simultaneously regrant.

The same pointer governs single-contender and two-contender choices. Grant means
slot ownership, not a handshake. Path state gates the single address acceptance,
W beat phase and response routing. Unmapped requests cannot request an arbiter.
Reset clears owner_valid/grant and restores M0 preference. Under continuous
eligibility and eventual completion, contenders alternate at this slot; no cycle
latency bound is promised for stalled endpoints. Tracker AW-first admission is
a separate, unchanged policy.

## Implemented behavior

Decoder, arbiter, tracker and both paths implement the contracts above. The top
combines functional outputs without changing its ports. Wrong WID/WLAST or
response ID/RLAST is contained by stalling that phase; no synthetic completion
or malformed-traffic recovery is promised. See read_write_design_and_integration.md
for FSMs, cycle timing, wiring and compatibility with the open structure_rework PR.

# Baseline v1 Interfaces

The selected external API is `axi3_if` with five named channels. The record API
from main is preserved as an equivalent core boundary. They are adapters around
the same circuit, not two different implementations.

## Public interface wrapper

```systemverilog
// Physical link indices are ascending. All endpoints use the same clock/reset.
axi3_if #(.ID_WIDTH(2)) master_links [0:1] ();
axi3_if #(.ID_WIDTH(3)) slave_links [0:1] ();
axi_interconnect_if_top u_fabric (
  .clk(clk), .rst_n(rst_n), .m_if(master_links), .s_if(slave_links)
);
```

`axi3_if.initiator` drives AW/W/AR payloads and VALID, plus BREADY/RREADY.
`axi3_if.target` drives AWREADY/WREADY/ARREADY, plus B/R payloads and VALID.
The fabric is a target on m_if and an initiator on s_if. The interfaces contain
signals only; clk and rst_n are explicit top ports shared with endpoints.

| Channel | Payload signal names | Additional handshake |
| --- | --- | --- |
| AW | AWID, AWADDR[31:0], AWLEN[3:0], AWSIZE[2:0], AWBURST[1:0] | AWVALID/AWREADY |
| W | WID, WDATA[127:0], WSTRB[15:0], WLAST | WVALID/WREADY |
| B | BID, BRESP[1:0] | BVALID/BREADY |
| AR | ARID, ARADDR[31:0], ARLEN[3:0], ARSIZE[2:0], ARBURST[1:0] | ARVALID/ARREADY |
| R | RID, RDATA[127:0], RRESP[1:0], RLAST | RVALID/RREADY |

ID is 2 bits on each m_if and 3 on each s_if. The wrapper checks these widths in
simulation. Do not lint an unbound interface top with both links using the
interface's default ID width: instantiate correctly sized links, as the test
harness does. No LOCK/CACHE/PROT sidebands are silently inferred.

## Record core

| Port | Fabric direction | Type/shape |
| --- | --- | --- |
| clk, rst_n | input | logic each |
| m_req_i | input | axi3_pkg::m_req_t [0:1] |
| m_rsp_o | output | axi3_pkg::m_rsp_t [0:1] |
| s_req_o | output | axi3_pkg::s_req_t [0:1] |
| s_rsp_i | input | axi3_pkg::s_rsp_t [0:1] |

Packed payload records use lower-case fields: address `{id,addr,len,size,burst}`,
W `{id,data,strb,last}`, B `{id,resp}`, R `{id,data,resp,last}`. Request bundles
contain aw/awvalid, w/wvalid, bready, ar/arvalid, rready. Response bundles contain
awready, wready, b/bvalid, arready, r/rvalid. Master/slave request widths remain
238/241; response widths remain 142/144 bits. Tests assert the frozen widths.

## Internal control contract

| Signal | Source -> destination | Meaning |
| --- | --- | --- |
| aw_request/ar_request | Raw master VALID -> tracker | Request to reserve a direction |
| aw_allow/ar_allow | Tracker -> paths | Registered sticky reservation, mutually exclusive per master |
| aw_accept/ar_accept | Paths -> tracker | **Upstream** address capture event |
| write_done/read_done | Paths -> tracker | Upstream B/final-R handshake |
| request[s][m] | Saved legal address -> arbiter s | Captured master waiting/owning this slave |
| owner/owned | Arbiter -> path | Physical owner retained to final upstream completion |
| release_slot | Path -> arbiter | Final upstream response handshake in DRAIN |

Each path has the record top ports plus its corresponding allow, accept and done
vectors `[1:0]`. Read drives AR/R only; write drives AW/W/B only; unused fields
are zero. Top copies fields explicitly. Do not register accept/done a second time,
bypass the tracker, or substitute downstream acceptance/completion for these events.

`axi_addr_decoder` takes addr_i[31:0], returns one-hot select_o[1:0] and hit_o.
`axi_arbiter` ports remain clk/rst_n, request_i[1:0], release_i, grant_o[1:0],
owner_o and owner_valid_o. Grant is registered ownership, not a handshake.

## Profile 7 integration

Wire formats and public ports are unchanged. Per-master read/write reservations
may coexist in profile 7; the frozen shared-admission mutual-exclusion statement
applies only to shared-capacity profiles. Same-direction acceptance remains blocked
until that direction's upstream completion. EARLY releases the real-slave owner
after capturing its final response, retaining the master's buffered response until
consumed. FAST changes registered handoff scheduling, not combinational isolation.
A master requiring read-after-write visibility must wait for the write B handshake
before presenting the dependent AR. No additional ordering between independently
in-flight read/write transactions is guaranteed.

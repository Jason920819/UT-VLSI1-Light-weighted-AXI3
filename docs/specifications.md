# AXI3 Restricted-Subset Specifications

Status: reviewable interface baseline; implementation is pending.

## Scope and authority

The original project docs establish two masters, two slaves, AW/W/B/AR/R,
VALID/READY, backpressure, 1/2-beat INCR and at most one outstanding transaction
per master. This baseline fixes address and data width at 32 bits as requested.
All other concrete choices below are **Proposed**, not recorded team approval.
This is a restricted AXI3 interface, not a full AXI3 implementation.

## Channel format

| Item | Baseline contract | Status |
| --- | --- | --- |
| Topology | 2 masters, 2 slaves | Project scope |
| Address / data | 32 / 32 bits | Baseline requirement |
| Channels | AW, W, B, AR, R; independent VALID/READY | Project scope |
| Burst | INCR, 1 or 2 beats; AxLEN = 4'h0 or 4'h1 | Project scope |
| Master / slave ID | 2 / 3 bits; slave ID = {master_index, local_id[1:0]} | Proposed |
| Transfer size | AxSIZE = 3'b010 (4 bytes); word aligned only | Proposed |
| Strobes | WSTRB[3:0], any mask including zero, byte lane k controls DATA[8*k +: 8] | Proposed |
| Clock / reset | Single clk; rst_n active low, synchronous | Proposed |
| Master capacity | One read OR write total, never one of each | Proposed interpretation of project limit |
| Slave capacity | One read slot and one write slot per slave | Proposed |
| Arbitration | Per slave/direction, fixed priority M0 over M1 | Proposed |
| Buffering | No payload queues or extra data pipeline; registered admission/ownership | Proposed |
| Write ordering | AW handshake precedes W handshake; no write interleaving | Proposed |

AxLEN stays four bits because this is AXI3. W carries WID; WID must match the
accepted AWID on every beat. The interconnect adds the same master prefix to
AWID, WID and ARID. Slaves echo the full extended ID in BID/RID. Routing uses
retained owner metadata and checks the prefix/local ID; return IDs strip the
prefix. An ID mismatch is a slave contract violation, not permission to reroute
the response to another master. No reordering or multiple local ID contexts exist.

## Address map (Proposed)

| Slave | Inclusive absolute range | Decode |
| --- | --- | --- |
| S0 | 0x0000_0000 - 0x0000_FFFF | (addr & 0xFFFF_0000) == 0x0000_0000 |
| S1 | 0x0001_0000 - 0x0001_FFFF | (addr & 0xFFFF_0000) == 0x0001_0000 |

Forward addresses unchanged. Beat n addresses addr + 4*n. Every byte of the
burst must remain in the selected window and the same 4 KiB page, with no
32-bit wrap. A two-beat burst at page offset 0xFFC is illegal; offset 0xFF8 is legal.

## Handshake and lifecycle (Proposed details)

All transfers occur on rising clk with VALID && READY && rst_n. Sources hold
VALID and the entire channel payload stable while stalled and must not wait for
READY to assert VALID. Destinations may stall indefinitely; liveness assumes
eventual READY, slave responses and legal source traffic. Do not introduce a
combinational dependency from a READY input to a VALID output.

The shared tracker first reserves a direction per master, before the path may
expose an address VALID to a slave. AW wins simultaneous AW/AR requests. A
reservation is sticky; late AW cannot cancel a reserved AR. Each slave/direction
then registers a fixed-priority owner and retains it through the final response.
Only that owner's address is forwarded. With no address queue, master-side and
slave-side address handshakes occur on the same edge. Allow adds eligibility;
it is neither READY nor an acceptance event. Exact cycle latency is not a promise.

AW acceptance starts a write outstanding interval. W may arrive before AW, but
WREADY remains low until AW is accepted. The source must present AW independently
of WREADY. Forward exactly AxLEN+1 beats; WLAST is asserted only on the final
beat. B becomes eligible only after AW and every W beat have handshaken.
The write completes only at master-side BVALID && BREADY, not at WLAST.

AR acceptance starts a read outstanding interval. Forward exactly AxLEN+1 R
beats, with RLAST only on the final beat. Completion is master-side
RVALID && RREADY && RLAST. Keep slots and master reservations through response
backpressure. No response bypasses an unaccepted request. One-cycle accept/done
events identify the physical master, not its local ID. No completion-edge refill:
the next reservation starts no earlier than the following cycle.

Different masters can operate concurrently, including read/write to the same
slave through its separate slots. One master's simultaneous read and write are
serialized. No bounded fairness guarantee is specified for this baseline.

## Unsupported traffic, sidebands and reset (Proposed)

Only legal mapped requests are supported. Unmapped addresses, wrong AxSIZE,
alignment, length, burst or boundary are not accepted: address READY stays low,
no slave VALID is emitted and no synthetic error response is generated. Such a
request can retain its master reservation indefinitely. This deliberate baseline
limitation requires legal-input assumptions; a DECERR responder is a future
alternative requiring team approval. Malformed W/R counts, WID, LAST and response
IDs are protocol violations to detect in verification, without promised recovery.

Pass slave OKAY (00), SLVERR (10) and DECERR (11) unchanged. EXOKAY (01) is
unsupported. LOCK[1:0], CACHE[3:0], PROT[2:0] are omitted at both boundaries;
external adapters must supply normal/non-exclusive LOCK=00, CACHE=0000,
PROT=000 when connecting full AXI3 endpoints. QOS, REGION and USER are not
exported. Exclusive/locked accesses, FIXED/WRAP, narrow/unaligned transfers,
write data interleaving, CDC and burst splitting are outside scope.

During reset hold all emitted VALID/READY and internal events low. A low rst_n
on a rising edge clears reservations, slot ownership and beat state. Assert reset
across at least one edge; all endpoints reset together and abandon in-flight
transactions. Resume with empty state after reset is sampled deasserted. No
reset-time response or transaction recovery is provided.

## Decisions for team review

Confirm every Proposed row above, the two address windows, AW-first admission,
ownership through B/final R, no same-edge refill, omitted sidebands and legal-input
stall policy. Revisit fairness and a DECERR responder before broad integration.

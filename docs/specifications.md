# AXI3 Restricted-Subset Specifications

Status: functional RTL implements this baseline; Proposed policies remain assumptions
for team review. See read_write_design_and_integration.md and validation_results.md.

## Scope and authority

The original project docs establish two masters, two slaves, AW/W/B/AR/R,
VALID/READY, backpressure, 1/2-beat INCR and at most one outstanding transaction
per master. The team has confirmed 128-bit data and round-robin arbitration.
Address width remains 32 bits. Other concrete choices below are **Proposed**,
not recorded team approval.
This is a restricted AXI3 interface, not a full AXI3 implementation.

## Channel format

| Item | Baseline contract | Status |
| --- | --- | --- |
| Topology | 2 masters, 2 slaves | Project scope |
| Address / data | 32 / 128 bits | Baseline address requirement / confirmed team data decision |
| Channels | AW, W, B, AR, R; independent VALID/READY | Project scope |
| Burst | INCR, 1 or 2 beats; AxLEN = 4'h0 or 4'h1 | Project scope |
| Master / slave ID | 2 / 3 bits; slave ID = {master_index, local_id[1:0]} | Proposed |
| Transfer size | AxSIZE = 3'b100 (16 bytes); 16-byte aligned only | Proposed full-width-only policy |
| Strobes | WSTRB[15:0], any mask including zero, byte lane k controls DATA[8*k +: 8] | Proposed |
| Clock / reset | Single clk; rst_n active low, synchronous | Proposed |
| Master capacity | One read OR write total, never one of each | Proposed interpretation of project limit |
| Slave capacity | One read slot and one write slot per slave | Proposed |
| Arbitration | Transaction-level round robin, independent per slave/direction | Confirmed algorithm; detailed rotation policy below is Proposed |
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

Forward addresses unchanged. Beat n addresses addr + 16*n. Each beat is 16
bytes; one/two beats carry 16/32 bytes. Address bits [3:0] must be zero. Every
byte of the burst must remain in the selected window and the same 4 KiB page,
with no 32-bit wrap. A two-beat burst at page offset 0xFF0 is illegal; offset
0xFE0 is legal. A one-beat burst at offset 0xFF0 is legal.

WSTRB[k] selects byte DATA[8*k +: 8] for k=0..15. Sparse masks, single-byte
masks and all-zero masks are allowed without changing AxSIZE or alignment.
Partial writes do not imply support for narrow or unaligned transfers.

## Handshake and lifecycle (Proposed details)

All transfers occur on rising clk with VALID && READY && rst_n. Sources hold
VALID and the entire channel payload stable while stalled and must not wait for
READY to assert VALID. Destinations may stall indefinitely; liveness assumes
eventual READY, slave responses and legal source traffic. Do not introduce a
combinational dependency from a READY input to a VALID output.

The shared tracker first reserves a direction per master, before the path may
expose an address VALID to a slave. AW wins simultaneous AW/AR requests. A
reservation is sticky; late AW cannot cancel a reserved AR. Each slave/direction
then registers a round-robin owner and retains it through the final response.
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
serialized. The tracker AW-first tie rule is independent of slave round robin.

Round-robin details (Proposed): each of the four slave/direction arbiters has an
independent next-owner bit, reset to M0. When idle, select that master if eligible,
otherwise select the other eligible master; if neither requests, keep the pointer.
Hold grant/owner through address stalls and the entire transaction. Only a release
while owner_valid is high advances next-owner to the opposite of the served
owner. This applies even if only one master requested. Do not advance on address
acceptance, W beats or non-final R beats, and do not regrant on the release edge.
A release while idle has no effect. With two continuously eligible contenders and
eventual transaction completion, service alternates; an eligible waiter can be
bypassed by at most one other transaction at a new allocation. There is no fixed
cycle bound when endpoints can stall indefinitely, and fairness is local to each
slave/direction rather than a global read/write scheduling guarantee.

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
stall policy. Confirm round-robin reset preference, independent pointers and
completion-based rotation; data width and the round-robin algorithm are already
confirmed. Review a DECERR responder before broad integration.

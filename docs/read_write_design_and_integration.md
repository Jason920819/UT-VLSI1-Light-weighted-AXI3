# Baseline v1 Read/Write Design and Integration

This guide describes the completed conservative streaming baseline. Frozen
behavior is specified in specifications.md. The earlier transparent/AW-first
implementation is retained in Git history and its branch, not used as v1.

## Compile and instantiate

Compile rtl/files.f in order: package, signal interface, decoder, arbiter,
tracker, read path, write path, record core, interface wrapper. The package must
precede every user of its types. Testbenches and endpoint memory models are not
part of the synthesizable file list.

The public top is axi_interconnect_if_top(clk,rst_n,m_if[0:1],s_if[0:1]). Instantiate
master links with axi3_if ID_WIDTH=2 and slave links with ID_WIDTH=3. The fabric
uses target modports upstream and initiator modports downstream. The equivalent
record top axi_interconnect_top is used for synthesis and has no interface ports.

| Channel | Master -> fabric | Fabric -> master | Fabric -> slave | Slave -> fabric |
| --- | --- | --- | --- | --- |
| AW | m_req.aw, awvalid | m_rsp.awready | s_req.aw, awvalid | s_rsp.awready |
| W | m_req.w, wvalid | m_rsp.wready | s_req.w, wvalid | s_rsp.wready |
| B | m_req.bready | m_rsp.b, bvalid | s_req.bready | s_rsp.b, bvalid |
| AR | m_req.ar, arvalid | m_rsp.arready | s_req.ar, arvalid | s_rsp.arready |
| R | m_req.rready | m_rsp.r, rvalid | s_req.rready | s_rsp.r, rvalid |

The interface form maps these fields to AWID/AWADDR/AWLEN/AWSIZE/AWBURST,
WID/WDATA/WSTRB/WLAST, BID/BRESP, ARID/ARADDR/ARLEN/ARSIZE/ARBURST,
RID/RDATA/RRESP/RLAST and each channel's VALID/READY. IDs are 2/3 bits; addresses
32, data 128, strobe 16, LEN 4, SIZE 3, BURST/RESP 2, LAST/VALID/READY 1.
Array indices are physical ports, not IDs. The wrapper is pure wiring.

## Shared master tracker

Each master has IDLE, WRITE_RESERVED, WRITE_ACTIVE, READ_RESERVED and READ_ACTIVE.
It also has a prefer-read bit, reset to zero. An idle tie uses that preference;
a sole requester is always chosen. Reservation is registered before upstream
address READY can assert. The matching address capture moves RESERVED to ACTIVE.
Final upstream B or R moves ACTIVE to IDLE and prefers the opposite direction
next time. No completion-edge refill or late-direction preemption is allowed.

Allow stays high in RESERVED and ACTIVE. Each path's has_q address-full bit
therefore independently prevents a second capture. A next address can remain
VALID to either slave while the current transaction is stalled without being
accepted. The unused direction's READY stays low. Accepted errors also count
as the master's one outstanding transaction until their response completes.

## Address capture and real-slave ownership

Upstream acceptance saves all address fields in address_q[master]. Decoding and
legality checks use this register, never a live address that might change after
acceptance. Each legal address requests exactly one slave arbiter. There are
four arbiters, one per real slave/direction. Each registers owner/valid before
the downstream address offer, holds ownership through the final upstream
response, then clears owner-valid and prefers the opposite master. Pointers
are independent, start at M0 and do not change on address/intermediate beats.

Each path drives unrelated bundle fields to zero. The top explicitly selects
AW/W/B from write and AR/R from read. Do not OR whole bundles or create multiple
drivers. Request/grant/allow are not AXI handshakes.

## Read state and dataflow

| Per-slave state | Behavior | Transition |
| --- | --- | --- |
| ADDRESS | If owned, offer saved AR and extended ID | Downstream AR handshake -> DATA, remaining=len+1 |
| DATA | RREADY if owning master's R register is empty | Capture R, validate ID/LAST/RESP and decrement remaining |
| DATA, last capture | Final slave R is stored, not yet delivered | -> DRAIN |
| DRAIN | Retain owner while final R is buffered/stalled | Upstream final R handshake -> ADDRESS and arbiter release |

Each master has one R register and a full/bad flag. Slave RREADY depends on
registered phase/full state, not master RREADY or incoming RID/LAST. Capture
stores payload and computes a bad flag. Correct RID must equal the saved local
ID plus owner prefix; RLAST must match remaining==1; EXOKAY is outside scope.
Simulation assertions identify violations. A bad register is held until reset.

Upstream RVALID depends on full and not-bad, and payload comes from the register.
On acceptance, full clears. A full register cannot pop/refill on one edge, so
normal read data has a deliberate bubble. Only the upstream final handshake
clears has_q and tracker, not a slave-side final capture.

For rejected addresses, the per-master read error generator fills the same R
register with zero data, saved ID and DECERR/SLVERR. Its five-bit error counter
generates exactly declared len+1 beats, including rejected lengths up to 16.
It uses no real arbiter and respects the same upstream backpressure and lifetime.

## Write state and dataflow

| Per-slave state | Behavior | Transition |
| --- | --- | --- |
| ADDRESS | Offer saved AW and extended ID | Downstream AW handshake -> DATA, remaining=len+1 |
| DATA | Accept upstream W into its empty W register, then forward stored W | Each slave W handshake decrements remaining |
| DATA, final W | Last buffered W reaches slave | -> RESPONSE |
| RESPONSE | BREADY if B register is empty | Capture and validate B -> DRAIN |
| DRAIN | Hold owner while B is buffered/stalled | Upstream B handshake -> ADDRESS and release |

WVALID can arrive before AW but WREADY remains low until legal downstream AW
acceptance. The master must produce AW independently of WREADY. Gaps between W
beats are allowed. A per-master input-left counter validates WID and WLAST when
capturing a beat. That check sets stored bad state and assertions; raw W payload
does not drive WREADY. The saved W is forwarded with owner prefix and the exact
128-bit data/16-bit strobe. The slave, not the fabric, applies byte enables.

Real slaves must eventually accept AW without first requiring downstream WVALID.
An endpoint that waits for WVALID before AWREADY needs an adapter or an independent
AW/W forwarding extension; the baseline's AW-first sequence would otherwise wait
indefinitely. This is an explicit restricted-endpoint contract, not a claim that
all broader AXI endpoint dependency choices are supported.

The downstream remaining counter advances only when the slave accepts W. This
separate counter is essential because upstream W acceptance fills a register
and is not the same event. Slave B must remain VALID until accepted; BREADY is
not enabled before the last W reaches the slave. A matching B is stored with
local ID restored. Its final upstream handshake releases ownership and the master.

Rejected AW requests enable W draining after upstream address capture. The same
W register consumes each correctly identified beat without emitting any real-
slave request. Only draining the final W enqueues the error B. No early B is
created even if BREADY was asserted throughout. Five-bit counters handle len=15.

## IDs, bursts, errors and reset

M0 local ID 10 becomes slave ID 010; M1 local ID 10 becomes 110. Slaves must
echo all three bits. Routing follows retained physical owner, never an unchecked
response ID. Correct responses strip the prefix. No local-ID reordering exists.

Successful bursts are 16-byte aligned 1/2-beat INCR. A widened last-byte check
rejects page/window crossing and overflow. Absolute addresses are preserved.
DECERR means unmapped start; SLVERR means a mapped request outside this subset.
All requested error beats still complete. Normal slave OKAY/SLVERR/DECERR passes
unchanged. Bad endpoint ID/LAST/EXOKAY is a different class: assertions plus
containment, requiring coordinated reset rather than a promised recovery protocol.

rst_n is synchronous active low and must be sampled low at a rising edge. Output
gating suppresses VALID/READY while low. Reset clears reservations/preferences,
address/full/bad flags, payload registers, ownership, counters and phases. Reset
all endpoints together and abandon in-flight traffic. Memory contents are an
external slave policy. Full AXI adapters must constrain omitted sidebands and
normal/non-exclusive traffic; no CDC or asynchronous recovery is implemented.

## Cycle example and buffer timing

For a legal write with an idle tracker/slave, E0 samples AWVALID, E1 captures the
upstream AW, E2 registers slave ownership and E3 can accept downstream AW. E4 can
capture the first upstream W, and E5 can forward it. A one-beat write can then
capture slave B at E6 if already offered, and deliver B at E7. Endpoint-generated
response latency may add cycles. Read follows the same reservation/address steps,
then captures R and delivers it on a later edge. These are earliest illustrative
edges, not a fixed service guarantee or measured Fmax.

An empty beat register can accept at an edge. In the next cycle its stored VALID
is visible. If consumed, full clears at that edge, and the following cycle can
accept another beat. There is no same-edge refill. Thus buffer throughput is
at most one beat every two clocks, an intentional baseline optimization target.

## Test and handoff checklist

1. Compile files.f in order; instantiate one selected top and correctly sized
   physical arrays. Do not combine the alternative PR #2 top/package with v1.
2. Connect every channel field from the tables, shared clk/rst_n and all 16
   strobes. Preserve the 128-bit upper lanes, WID and four-bit LEN.
3. Masters must hold stalled payloads and supply independent AW. Slaves must
   implement the declared burst, absolute addresses, correct IDs/LAST and stable
   B/R. Normal/non-exclusive restrictions apply to full-AXI adapters.
4. Keep the shared tracker, error generation, response buffers and ownership
   through upstream completion. Do not replace done with a slave response event.
5. Run check_syntax.py, run_regression.py and optionally run_synthesis.py. The
   wrapper is checked in lockstep against the record core. See validation_results.md.
6. Replace simulation endpoints with actual project endpoints and repeat tests,
   then run the course VCS/library/STA/physical flow. Generic synthesis is not PPA.
7. Preserve baseline-v1.0.0 and results/baseline_v1. Optimize on a separate branch
   using the identical external contract and frozen benchmark. See baseline_comparison.md.

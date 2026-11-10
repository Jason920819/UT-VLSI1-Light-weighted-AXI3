# AXI3 Interconnect Architecture

Status: functional decoder, arbiter, tracker and read/write paths are implemented.
Detailed operation and handoff: read_write_design_and_integration.md.

## Hierarchy and ownership

```text
axi_interconnect_top
  u_tracker : axi_master_tracker (shared across read and write)
  u_read    : axi_read_path
    g_decode[0:1].u_decoder : axi_addr_decoder
    g_slave[0:1].u_arbiter : axi_arbiter
  u_write   : axi_write_path
    g_decode[0:1].u_decoder : axi_addr_decoder
    g_slave[0:1].u_arbiter : axi_arbiter
```

The top receives two master request records and two slave response records. It
combines path outputs field by field: AW/W/B belong only to the write path;
AR/R belong only to the read path. Each path drives unused record fields to zero.
The package defines every exported field; see [interfaces](interfaces.md).

## Control flow (Proposed)

1. The top sends raw AWVALID/ARVALID vectors to the shared tracker.
2. An idle master gets a registered, sticky read or write reservation (AW first
   on a tie). Only its chosen allow bit is high. No slave address VALID may
   appear before this reservation exists.
3. The path qualifies its address using the decoder, legal burst checks and
   allow bit. For each slave it forms request[m] = address VALID && allow[m]
   && legal && decode_select[m][slave] && !master_owned[m]. The last term
   prevents a pending next address from acquiring another slave while active.
4. Each idle arbiter selects its preferred eligible master, otherwise the other,
   using its independent round-robin pointer (reset preference M0). Its one-hot grant,
   owner and owner_valid remain fixed through completion, even before address
   acceptance or while the slave stalls. Payload can remain at the master
   because the source holds VALID and payload until acceptance.
5. The owning path couples upstream and downstream address handshakes with
   no queue, then retains the slave index, original ID, AxLEN and beat progress.
   AW/AR accept pulses mark the one edge that starts the outstanding interval.
6. The write path admits W only after accepted AW and retains ownership through
   B; the read path retains ownership through the last R handshake. It forwards
   backpressure and restores local response IDs using retained metadata.
7. The final response handshake creates a per-master done pulse and the same
   cycle's per-slave arbiter release. Both owner and reservation clear at that
   edge. That arbiter also sets its next preference to the opposite of its
   completed owner; there is no completion-edge refill or combinational regrant.

The tracker lifecycle per master is IDLE -> RESERVED_READ/WRITE ->
ACTIVE_READ/WRITE -> IDLE. busy covers both reserved and active states. Allow
persists in both states, so paths must use their slot/accepted state to prevent
duplicate acceptance. An unchosen address channel may remain VALID while the
chosen transaction completes; its READY stays low. An illegal reserved request
can stall indefinitely under the proposed legal-input-only contract.

There are four independent slave slots: S0 read/write and S1 read/write. A slot
captures its owner before exposing address VALID and cannot be stolen by a
later request, regardless of the round-robin preference. Release occurs at the owning master's final
response handshake; with no response queue this is also the slave handshake.
Each slot has its own round-robin history; rotating one does not affect the
other three. Registered ownership/admission are control state, not added payload
pipelines. The tracker AW-first tie rule remains separate from slot arbitration.

## Concurrency and timing

The two masters can target different slaves in parallel. Different masters may
use the read and write slots of one slave concurrently. A single master holds
only one reservation total, so it never has overlapping read/write transactions.
Admission and arbitration do not rely on response READY to produce VALID.
All state uses one clock and synchronous active-low reset. Earliest no-stall
latency is documented in the integration guide; timing closure requires course-tool signoff.
Round robin prevents repeated bypass
at a slot under continuous eligibility and eventual completion; endpoint stalls
prevent an unconditional cycle bound. Data is 128 bits (16 bytes) per beat, with
16-byte alignment, AxSIZE=100 and 16-bit WSTRB; address width remains 32 bits.

## Implementation boundary

All fabric leaves are functional and preserve the baseline interface. The
regression checks forwarding, ownership, admission, bursts, backpressure and reset.
External endpoint adapters, reconciliation with PR #2 and physical signoff remain
integration work. No locked/exclusive, CDC, burst splitting or DECERR responder
is added. See [specifications](specifications.md) and [verification plan](verification_plan.md).

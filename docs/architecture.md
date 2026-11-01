# AXI3 Interconnect Architecture

Status: structural wiring exists; every leaf remains an inert skeleton.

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
   && legal && decode_select[m][slave].
4. An idle arbiter registers M0 if eligible, otherwise M1. Its one-hot grant,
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
   edge; there is no completion-edge refill or combinational regrant.

The tracker lifecycle per master is IDLE -> RESERVED_READ/WRITE ->
ACTIVE_READ/WRITE -> IDLE. busy covers both reserved and active states. Allow
persists in both states, so paths must use their slot/accepted state to prevent
duplicate acceptance. An unchosen address channel may remain VALID while the
chosen transaction completes; its READY stays low. An illegal reserved request
can stall indefinitely under the proposed legal-input-only contract.

There are four independent slave slots: S0 read/write and S1 read/write. A slot
captures its owner before exposing address VALID and cannot be stolen by a
later higher-priority request. Release occurs at the owning master's final
response handshake; with no response queue this is also the slave handshake.
Registered ownership/admission are control state, not added payload pipelines.

## Concurrency and timing

The two masters can target different slaves in parallel. Different masters may
use the read and write slots of one slave concurrently. A single master holds
only one reservation total, so it never has overlapping read/write transactions.
Admission and arbitration do not rely on response READY to produce VALID.
All state uses one clock and synchronous active-low reset. Exact latency and
timing closure remain implementation work; fixed priority has no fairness bound.

## Implementation boundary

Decoder outputs, arbiter grants, tracker allows, path requests, READY, VALID and
events are all constant zero in this revision. Top wiring and leaf instantiation
are real, but no placeholder is a working decoder, arbiter, tracker or datapath.
Implementation must replace those assignments and add state/assertions according
to [specifications](specifications.md) and [verification plan](verification_plan.md).

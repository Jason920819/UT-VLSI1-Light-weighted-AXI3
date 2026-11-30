# Frozen Baseline v1 Specifications

Status: selected by the project owner on 2026-11-13, implemented and tested.
These choices supersede the earlier Proposed policies. Features outside this
subset must be evaluated as separate extensions, not silently added to baseline.

| Item | Frozen contract |
| --- | --- |
| Topology | Two masters, two real slaves, one clock domain |
| Address/data | 32/128 bits; 16 bytes per full-width beat |
| Channels | AXI3 AW/W/B/AR/R with WID and four-bit AxLEN |
| IDs | Master 2 bits; slave 3 bits = {physical_master, local_id} |
| Successful bursts | INCR, AxLEN=0 or 1, AxSIZE=100, 16-byte alignment |
| Boundaries | All burst bytes in one slave window and one 4 KiB page, no wrap |
| Byte writes | Any 16-bit WSTRB, including zero; lane k selects DATA[8*k +: 8] |
| Master capacity | At most one reserved/active read OR write, total |
| Slave capacity | One read slot and one write slot per real slave |
| Direction admission | Per-master round robin on idle AW/AR ties; reset prefers AW |
| Slave arbitration | Independent round robin per slave/direction; reset prefers M0 |
| Lifetime | Master/slot remain owned through upstream B or final R handshake |
| Buffers | One address slot per master/direction; one W/B/R register per master |
| Queue policy | Full buffer must drain before refill; no combinational lookahead |
| Write ordering | Upstream AW before W; real-slave AW before accepting legal W |
| Reset | Synchronous active-low rst_n, endpoints reset together and abandon traffic |

## Address map

| Slave | Inclusive absolute range |
| --- | --- |
| S0 | 0x00000000-0x0000FFFF |
| S1 | 0x00010000-0x0001FFFF |

Forward addresses unchanged. Beat n is at start + 16*n. One beat at page offset
FF0 and two at FE0 succeed; two at FF0 do not. A widened last-byte calculation
checks page, window and 32-bit overflow before selecting a real slave.

## Admission and handshakes

Every transfer is sampled on rising clk with VALID && READY && rst_n. Sources
hold VALID and payload until accepted and never wait for READY to assert VALID.
All fabric outputs depend on registered state/payload (and reset), not external
data, VALID or READY in the current cycle. No output pipeline has READY lookahead.

An idle tracker reserves a direction before asserting upstream address READY.
On a tie it uses its saved preference, initially write. Completion sets the
preference to the opposite direction, even after sole-requester service. A
reservation cannot be preempted. No reservation is refilled on completion edge.
This prevents direction starvation under sustained requests and eventual progress;
it cannot guarantee a cycle bound if an endpoint stops responding.

The upstream AW/AR handshake stores a full address record. Downstream address
acceptance is a later, distinct event. The saved slot blocks any next upstream
address until final response completion. W may be offered early but remains
stalled until legal downstream AW acceptance. WID must equal saved AWID.

The downstream endpoint contract is deliberately AW-first: a real slave must
eventually accept AW without requiring this fabric to assert WVALID first.
Some broader AXI implementations can wait for both channels; such endpoints
need an adapter or a later independently tracked AW/W forwarding extension.
This baseline does not claim interoperability with every AXI-permitted channel
dependency. Its test slaves accept addresses independently of write data.

Each slave arbiter registers its owner before an address offer, retains it
through final upstream response, then rotates preference to the opposite master.
Address stalls, intermediate beats and idle releases do not rotate preference.
Read and write slots are independent; a single master still uses only one total.

## Error responses

| Request condition | Result |
| --- | --- |
| Unmapped start address, including high/wrapping unmapped starts | DECERR |
| Mapped start but unsupported length/size/burst/alignment/page/window span | SLVERR |
| Legal mapped request | Slave's OKAY/SLVERR/DECERR passes unchanged |

Rejected addresses are accepted into their master slot and never reach a real
slave. Each read error returns exactly AxLEN+1 beats of zero data, original ID,
the error response on every beat, and RLAST only on the last beat. Each write
error consumes exactly AxLEN+1 W beats with correct WID/LAST before returning one
B response. Five-bit counters support draining/reporting all 1..16 AXI3 beats
even though successful bursts are limited to 1/2. Errors use no real-slave slot.

Wrong WID/WLAST or slave BID/RID/RLAST/EXOKAY is an endpoint protocol violation.
Capture-side assertions identify it. Bad captured beats/responses are contained
in their register and not forwarded; reset is required. No automatic recovery,
timeout, fabricated success or error response for malformed sources is promised.

## Scope boundaries

LOCK, CACHE, PROT, QOS, REGION and USER are not present. Full-AXI endpoint adapters
must restrict traffic to normal non-exclusive accesses and supply downstream
LOCK=00, CACHE=0000 and PROT=000 as needed. Narrow/unaligned successful accesses,
FIXED/WRAP success, interleaving, exclusives, multiple outstanding, CDC and burst
splitting are outside scope. Reset is held low across a clock edge and shared
with endpoints. No in-flight recovery or memory-content reset is performed.

## Selectable architecture contract (final delivery)

The table above describes the frozen baseline, not every selectable architecture.
The retained address optimization A/profile 0 preserves its capacity and ordering.
Profile 3 enables FAST handoff and EARLY slave release but retains one total
reserved/active transaction per master. Profile 7 additionally enables SPLIT:
each master may have one read and one write in flight, but never two of the same
direction. A dependent read must not present ARVALID until the preceding write's
BVALID/BREADY handshake completes. Independent reads and writes may overlap only
when the system does not require extra cross-direction ordering; tests use disjoint
addresses. This is a changed capacity/ordering contract, not baseline equivalence.
Address map, IDs, byte strobes, successful 1/2-beat INCR subset, full error beat
responses, registered isolation, AW-first endpoint contract and coordinated
synchronous reset are unchanged. Reset cancels in-flight transactions; verification
must record those cancellations rather than count them as completions.

Unconfigured RTL defaults to profile 0. The explicit final build entry is
`bash scripts/build_profile7.sh NEW_OUTPUT_DIRECTORY`, which sets
`AXI3_ARCH_PROFILE=7`. Synthesis uses
`bash scripts/run_lrc_implementation.sh --arch-profile 7 --clock-ns 6 --output NEW_DIR`.
No four-beat definition is enabled by these entries.

# Verification Plan

## Current automated checks

Run `python3 scripts/run_regression.py` for fatal-warning RTL lint, assertion-enabled
builds, directed control tests and five seeded end-to-end simulations. See
[validation results](validation_results.md) for the actual run and limits, and
[integration guide](read_write_design_and_integration.md) for test details.
The table below remains the broader signoff plan; it is not a claim of exhaustive
functional/code coverage or course-tool signoff.

Run `python scripts/check_syntax.py` from the repository root with pyslang 12.1.0.
The checker parses all files in rtl/files.f, elaborates axi_interconnect_top,
rejects semantic errors, checks module instance counts and record widths, and
scans tracked SV/Markdown/Python/file-list text for CJK characters. The scanner
is a language guard, not a complete natural-language detector. No functional
behavior is asserted by a successful parse. Unused bundled channel fields and
package constants are expected; no broad warning suppression is added to RTL.

Optional independent lint: `verilator --lint-only -Wno-fatal --top-module
axi_interconnect_top -f rtl/files.f`. Record the actual tools run; do not claim
Verilator, simulation, synthesis or protocol tests passed without running them.

## Functional signoff checklist

| Area | Stimulus | Required observation |
| --- | --- | --- |
| Basic routing | Each master x each slave x read/write x 1/2 beats | Correct address/data, exactly one acceptance and completion |
| IDs | All four local IDs on both masters; same ID on competing masters | Prefix on AW/W/AR, matching slave BID/RID and restored local ID |
| Address map | Both window endpoints, 16-byte-aligned offsets, 1-beat at FF0 and 2-beat at FE0 | Correct one-hot destination and unchanged absolute addresses |
| Illegal address | Unmapped, page offset FF0 for 2 beats, crossing window, wrap | No address handshake or slave offer; no expected error response |
| Illegal subset | Wrong AxLEN/SIZE/BURST or unaligned address | No acceptance; flag input-assumption violation |
| Arbitration | Both masters same slot, late M0 while M1 address stalled | Reset favors M0; later ties follow round-robin history; stalled owner cannot be stolen |
| Capacity | AW and AR same master same cycle, then late competing direction | One sticky direction; AW tie priority; never two outstanding |
| Reservation | Stall AR, later assert AW; stall response; hold next address VALID | Reserved direction stable, no premature refill/acceptance |
| Concurrency | Different slaves; different masters read/write same slave | Independent slots make progress under fair endpoint behavior |
| AW/W independence | WVALID before AW, AW before W, gaps between beats | WREADY low before AW; no cyclic source wait; no interleaving |
| Backpressure | Stall each of AW/W/B/AR/R separately and together | VALID/payload stable, ownership retained, no loss/duplication |
| Write completion | Stall B after WLAST; 16-bit WSTRB: zero, all ones, each single lane, alternating and sparse masks | Master busy until B handshake; correct masked byte updates |
| Read completion | Stall intermediate/final R; inject wrong LAST/count | Release only on legal final handshake; monitor flags violations |
| Responses | Slave OKAY/SLVERR/DECERR; wrong ID/prefix or EXOKAY | Supported RESP passes unchanged; monitor flags violations |
| Reset | Reset idle, reserved/stalled address, W/R beat and stalled B/RLAST | All state clears; no ghost response; scoreboard abandons in-flight traffic |
| Round robin | Both contenders continuously eligible across completions | Alternate service; an eligible waiter is bypassed at most once per slot |
| Pointer update | Single contender, idle cycles/release, stalled AW/AR, W beats, intermediate R, final B/R | Rotate opposite served owner only on valid final release; idle release has no effect |
| Independent pointers | Interleave S0/S1 read/write completions | Only the completing slot rotates; reset restores M0 in all four |
| Arbitration latency | Keep a contender pending while stalling endpoints | Retain owner; use endpoint bounds for timeouts, not an unconditional cycle limit |

## Assertions and scoreboard

Assert 128-bit W/R data and 16-bit WSTRB at both boundaries. Scoreboard each
of the 16 byte lanes, including lanes 4..15, with distinguishable upper data bits.
Exercise AxSIZE=100 and address stride=16; reject AxSIZE=010 and addresses that
are 4-byte aligned but not 16-byte aligned.
Check single beats ending at FFF and two beats starting at FE0, plus the invalid
two-beat FF0 case. Partial masks must preserve disabled bytes without changing SIZE.

Assert one-hot-or-zero decode and grants, grant/owner agreement, stable owner until
release, and VALID/payload stability under stall. Per master assert mutual exclusion
of aw_allow/ar_allow, accept requires the matching reservation, and no acceptance
while already active. Verify exactly AxLEN+1 handshakes, WID=AWID, extended response
ID matching retained metadata, WLAST/RLAST position and B only after all W beats.
Assert no event during reset, no unexpected response, no early slot release and
no same-edge refill. Assert round-robin preference changes only on valid release,
becomes the opposite completed owner, persists through idle/stalls, and resets to
M0 independently per slot. Check addresses against full-burst and 4 KiB boundaries.

Use two master drivers and two independently stalled slave models. A byte-addressed
scoreboard applies WSTRB only on accepted writes and compares every accepted R
beat, ID, RESP and completion count. Generate legal traffic for supported regressions;
run protocol violations separately as negative monitor tests, with bounded observation
windows for intentionally stalled illegal requests. Randomize all five channels'
delays and cover master/slave/direction/length/local-ID combinations and simultaneous
handshakes. Cover IDLE/reserved/active transitions and reset in each state.

Safety checks need no fairness assumption. Liveness requires legal requests,
eventual endpoint progress and continuous eligibility for local round-robin fairness.
Use bounded timeouts only with explicit endpoint delay and arbitration bounds.
Do not treat an unstated service latency as a verified guarantee.

## Historical skeleton validation

On 2026-11-01, pyslang 12.1.0 parsed and semantically elaborated all seven SV
files for the 128-bit/round-robin skeleton with zero diagnostics. The top and
11 descendant instances matched the expected hierarchy; request record widths
238/241 and response record widths 142/144 (master/slave) and the project CJK scan
passed. `git diff --check` also passed. Verilator was unavailable; independent
lint, functional simulation and synthesis were not run. These results apply to
the inert skeleton milestone only.

## Exit criteria

The current regression passes its supported directed/random tests and assertions,
with zero scoreboard errors and balanced transaction accounting. Formal proof,
quantitative code coverage, exhaustive malformed-source testing, every reset
interleaving and all single-lane strobe patterns remain signoff extensions.
Syntax/elaboration alone is insufficient. Physical design results require
appropriate synthesis, timing and implementation checks.

# Verification Plan

## Checks applicable to this skeleton

Run `python scripts/check_syntax.py` from the repository root with pyslang 12.1.0.
The checker parses all files in rtl/files.f, elaborates axi_interconnect_top,
rejects semantic errors, checks module instance counts and record widths, and
scans tracked SV/Markdown/Python/file-list text for CJK characters. The scanner
is a language guard, not a complete natural-language detector. No functional
behavior is asserted by a successful parse. Unused input/internal signals in
inert stubs are expected; no broad warning suppression is added to RTL.

Optional independent lint: `verilator --lint-only -Wno-fatal --top-module
axi_interconnect_top -f rtl/files.f`. Record the actual tools run; do not claim
Verilator, simulation, synthesis or protocol tests passed without running them.

## Functional tests required after implementation

| Area | Stimulus | Required observation |
| --- | --- | --- |
| Basic routing | Each master x each slave x read/write x 1/2 beats | Correct address/data, exactly one acceptance and completion |
| IDs | All four local IDs on both masters; same ID on competing masters | Prefix on AW/W/AR, matching slave BID/RID and restored local ID |
| Address map | Both window endpoints, all word offsets, 2-beat at page offset FF8 | Correct one-hot destination and unchanged absolute addresses |
| Illegal address | Unmapped, page offset FFC for 2 beats, crossing window, wrap | No address handshake or slave offer; no expected error response |
| Illegal subset | Wrong AxLEN/SIZE/BURST or unaligned address | No acceptance; flag input-assumption violation |
| Arbitration | Both masters same slot, late M0 while M1 address stalled | M0 wins idle tie; retained M1 offer cannot change or be stolen |
| Capacity | AW and AR same master same cycle, then late competing direction | One sticky direction; AW tie priority; never two outstanding |
| Reservation | Stall AR, later assert AW; stall response; hold next address VALID | Reserved direction stable, no premature refill/acceptance |
| Concurrency | Different slaves; different masters read/write same slave | Independent slots make progress under fair endpoint behavior |
| AW/W independence | WVALID before AW, AW before W, gaps between beats | WREADY low before AW; no cyclic source wait; no interleaving |
| Backpressure | Stall each of AW/W/B/AR/R separately and together | VALID/payload stable, ownership retained, no loss/duplication |
| Write completion | Stall B after WLAST; varying legal WSTRB including zero | Master busy until B handshake; correct masked byte updates |
| Read completion | Stall intermediate/final R; inject wrong LAST/count | Release only on legal final handshake; monitor flags violations |
| Responses | Slave OKAY/SLVERR/DECERR; wrong ID/prefix or EXOKAY | Supported RESP passes unchanged; monitor flags violations |
| Reset | Reset idle, reserved/stalled address, W/R beat and stalled B/RLAST | All state clears; no ghost response; scoreboard abandons in-flight traffic |
| Arbitration latency | Continuous M0 traffic with M1 pending | Measure M1 service latency including mandatory refill bubbles; no bound is specified |

## Assertions and scoreboard

Assert one-hot-or-zero decode and grants, grant/owner agreement, stable owner until
release, and VALID/payload stability under stall. Per master assert mutual exclusion
of aw_allow/ar_allow, accept requires the matching reservation, and no acceptance
while already active. Verify exactly AxLEN+1 handshakes, WID=AWID, extended response
ID matching retained metadata, WLAST/RLAST position and B only after all W beats.
Assert no event during reset, no unexpected response, no early slot release and
no same-edge refill. Check addresses against full-burst and 4 KiB boundaries.

Use two master drivers and two independently stalled slave models. A byte-addressed
scoreboard applies WSTRB only on accepted writes and compares every accepted R
beat, ID, RESP and completion count. Generate legal traffic for supported regressions;
run protocol violations separately as negative monitor tests, with bounded observation
windows for intentionally stalled illegal requests. Randomize all five channels'
delays and cover master/slave/direction/length/local-ID combinations and simultaneous
handshakes. Cover IDLE/reserved/active transitions and reset in each state.

Safety checks need no fairness assumption. Liveness requires legal requests,
eventual endpoint progress and absence of endless higher-priority contention.
Use bounded timeouts only with explicit endpoint delay and arbitration bounds.
Do not treat an unstated service latency as a verified guarantee.

## Recorded skeleton validation

On 2026-11-01, pyslang 12.1.0 parsed and semantically elaborated all seven SV
files with zero diagnostics. The top and 11 descendant instances matched the
expected hierarchy; request/response record widths and the project CJK scan
passed. `git diff --check` also passed. Verilator was unavailable; independent
lint, functional simulation and synthesis were not run. These results apply to
the inert skeleton milestone only.

## Exit criteria

Functional baseline completion requires all supported directed/random tests, all
assertions, coverage review, zero scoreboard errors, and no lost/duplicated/misrouted
traffic. Syntax/elaboration alone meets only the skeleton milestone. Physical design
results follow working RTL and appropriate synthesis checks.

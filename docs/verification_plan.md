# Baseline v1 Verification

Run `python3 scripts/check_syntax.py` and `python3 scripts/run_regression.py`.
Warnings about widths, latches, multiple drivers and combinational loops are not
waived. Expected unused bundle fields/constants and empty optional connections
are waived; testbenches additionally allow blocking scoreboard assignments and
mixed timescales. No broad warning waiver is embedded in RTL.

| Test | Required observation |
| --- | --- |
| Control unit tests | Sticky grants; M0 reset preference; repeated contender alternation; fallback; read/write tie alternation; no completion-edge refill |
| End-to-end matrix | Both masters/slaves, 1/2 beats, every local ID, both directions |
| Data scoreboard | Independent model/expected memories; all 128 bits; every single-byte strobe plus zero/full/alternating/sparse masks |
| Concurrency | Different slaves, same-slot contention, simultaneous same-slave read/write |
| Capacity | One total transaction; pending next address cannot bypass a stalled B/R |
| Address buffers | Compare downstream address against saved upstream acceptance, not live input |
| Backpressure | Nonzero stalls on all five channels; whole-payload VALID stability assertions |
| Direction fairness | Six reads/six writes alternate while both requests remain pending |
| Errors | Nine rejected-address classes, both directions; all declared AXI3 lengths 1..16; exact error beat count/ID/LAST and zero read data; no real-slave offer |
| Error concurrency | One master's decode error while the other runs normal memory traffic |
| Reset | Idle/reserved address, partial W, stalled B, intermediate/final R; clean later progress |
| Interface wrapper | Full core/wrapper output equality on every cycle, including error tests |
| Boundary isolation | Between-edge perturbations do not change external outputs in address/W/B/AR/R states |
| Protocol monitors | Separate runs must fail with the specific WID/WLAST/BID/RID/RLAST/BRESP/RRESP assertion, not a generic crash/watchdog |
| Deterministic benchmark | Four workloads; exact completed counts; latency and bytes/cycle emitted as JSON |

Five legal/error traffic seeds are 1,7,42,2026,920819. Both SEED and Verilator's
runtime seed are supplied for old/current simulator behavior. Testbench drivers
use a packed stimulus vector wired into the unpacked DUT ports, avoiding older
Verilator task-update issues. A watchdog and per-tool subprocess timeouts prevent
silent hangs. Source/payload stability is assumed for real endpoint integration.

`python3 scripts/run_synthesis.py` uses Yosys/slang for generic synthesis, checks
structural consistency, zero combinational SCCs and no latch cells, and runs a
netlist graph check for direct external data-input/output paths. Flip-flop Q
outputs terminate traversal; only rst_n is an allowed primary dependency.

Current results are in validation_results.md and results/baseline_v1/. These
tests do not constitute formal proof, exhaustive state/code coverage, full AXI3
compliance, technology timing, gate-level simulation or power signoff. Additional
endpoint VIP, formal checks and library-based implementation are future signoff
work. Intentional protocol violations are expected-failure tests, not successful
transaction completions or evidence of automatic hardware recovery.

# Preserving and Comparing Baseline v1

The immutable reference is annotated tag `baseline-v1.0.0`, with the selected
contract in specifications.md and recorded data in results/baseline_v1/. The
baseline branch is for delivery/review; use the tag, not a moving branch head,
to identify an experiment. Do not force-move or delete the tag.

The one-time owner-authorized delivery-document alignment is recorded in
baseline_release_notes.md. Historical run identities remain unchanged in their
archived evidence; the refreshed release has identical frozen RTL/workload hashes.

```sh
git switch -c optimization/one-change baseline-v1.0.0
python3 scripts/run_regression.py
python3 scripts/run_synthesis.py
python3 scripts/compare_results.py
```

Run these in a clean checkout with the same tools as the reference. If the
machine/tool differs, rerun the tag on that same machine/tool into a separate
reference JSON, then use --reference to compare. The script intentionally
rejects mismatched simulator/workload hashes or scenario/transaction/beat counts.
It checks the testbench, interface harness and runner, but allows RTL hashes to
differ. Do not edit the frozen workload only on the optimized branch. If a new
workload is needed, run identical sources on both designs and retain both results.

## Fixed benchmark definition

Each participating master issues 16 write/read pairs with all four local IDs,
fixed addresses, no deliberate source gaps or endpoint stalls. The slave can
accept W every cycle and supply consecutive R beats; data remains scoreboard-
checked. Scenarios are one master/one beat, one master/two beats, two masters to
different slaves/two beats, and two masters sharing a slave/two beats. Upstream
request submission/turnaround is identical between versions.

Latency is cycles from upstream AW/AR handshake to upstream B/final-R handshake.
Scenario elapsed cycles also include request reservation/submission overhead.
Bytes/cycle sums accepted upstream W and R beats times 16 divided by elapsed
cycles; it is aggregate read+write workload throughput, not pure channel peak.
Single-entry buffers intentionally have bubbles. No 10 ns simulation clock is
interpreted as an achieved hardware frequency.

The benchmark JSON records source SHA-256 values normalized to LF, simulator,
workload, counts, elapsed cycles, mean read/write latency and bytes/cycle. Results
include only four fixed workloads and do not establish a universal speedup.
An optimized design must still pass error, backpressure, fairness, reset and
capacity tests, including unmeasured workloads.

## PPA experiment rules

Generic synthesis results are a useful sanity/storage/logic comparison only.
Fix the same Yosys/slang version, script and top to compare generic cells. Real
PPA must fix the course technology library/corner, voltage/temperature, clock
target/uncertainty, I/O delays/loads, reset/clock assumptions, synthesis effort,
floorplan/utilization, placement/routing settings and activity stimulus.

Report standard-cell area, critical delay/achieved Fmax, power under the same
activity and corner, cycle latency, throughput, and area-delay/energy measures
where useful. Record failing timing as a failure, not as a comparable achieved
frequency. Record tool/version, commit/tag, constraints and workload for both.
No technology PPA number is filled in until the actual library/flow is run.

## Useful optimization sequence

1. Measure first, then add a two-entry elastic buffer or a correct pop/refill path
   to remove one-beat bubbles while preserving registered READY isolation.
2. Reduce reservation/arbitration bubbles with proven capacity/ownership checks.
3. Share duplicated per-master address/control storage where safe, or simplify
   mux/decode logic based on synthesis/timing reports.
4. Evaluate placement or additional pipeline stages against both latency and Fmax.

Multi-outstanding, longer successful bursts or changed widths are feature
extensions. Compare them as a separate design experiment, not as the same-function
baseline optimization. Retain error behavior, round-robin fairness, IDs, reset and
sideband restrictions. Use one change per experiment to explain the result.

If a baseline correctness bug is found, retain v1.0.0, document and tag a patch
version, then rerun both reference and candidate. Never improve a result by
weakening tests, removing features or silently rewriting the original baseline.

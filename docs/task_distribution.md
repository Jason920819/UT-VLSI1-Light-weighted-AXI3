# Baseline v1 Handoff Responsibilities

The baseline fabric RTL, public wrapper, testbench and reproduction scripts are
implemented. Team member names are intentionally not assigned here.

| Work | Deliverable |
| --- | --- |
| Integration owner | Choose baseline-v1.0.0, connect physical M0/M1/S0/S1 and shared clock/reset; adapt full endpoint sidebands if needed; rerun regression with actual endpoints |
| Verification owner | Preserve the baseline workload; add endpoint/VCS/formal/coverage checks; record seeds/tool versions and failures |
| Physical-design owner | Fix technology library, constraints and flow; produce baseline area/STA/power and implementation results |
| Optimization owner | Branch from the immutable tag; retain functionality/API; change one architectural feature at a time and compare under the same tests/flow |
| Project owner | Review/merge the baseline PR, retain immutable tag and comparison records; prevent competing PR #2/#3 architectures from being combined accidentally |

No remaining role is expected to fill in a fabric RTL skeleton. External CPUs,
DMA engines, memory macros and course-specific physical scripts are outside the
interconnect repository's baseline implementation boundary.

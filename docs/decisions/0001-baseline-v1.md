# ADR 0001: Freeze a Conservative Registered Streaming Baseline

Date: 2026-11-13. Status: accepted by project-owner instruction in this session.

The project owner authorized completing the previously recommended architecture
and preserving an unoptimized reference for later comparison. Baseline v1 uses
the tested PR #3 streaming fabric as its starting point, adds an explicit
five-channel interface wrapper, fair read/write admission, complete rejected-
request responses and small fully registered channel storage.

The frozen choices in specifications.md are no longer Proposed. ID widths are
2/3 bits. Successful bursts are 1/2-beat, aligned full-width INCR. Capacity is one
total transaction per master and one slot per slave/direction. An internal error
responder completes rejected requests without using a real-slave slot.

PR #2's alternate interface/sequencer architecture is not merged wholesale. Its
4/5-bit IDs and 16-beat endpoint buffering are not selected. The baseline provides
a new stateless `axi3_if` wrapper around the record core; code from PR #2 requires
an explicit adapter/port before reuse. Do not combine competing tops/packages.
The baseline PR supersedes the earlier PR #3 implementation; neither earlier
branch is force-updated or silently merged into main.

One-entry buffers intentionally do not refill on a pop edge. Tracker and slot
allocation have completion bubbles. There is no speculative arbitration, deeper
queue, burst-wide storage, multi-outstanding support or critical-path tuning.
These simple choices are useful controlled optimization targets. Normal synthesis
constant folding and logic optimization still apply and must use the same flow
for baseline and candidate.

The project owner authorized the one-time documentation/reference alignment
recorded in baseline_release_notes.md, with unchanged RTL and workload hashes.
After that alignment, keep baseline-v1.0.0 fixed. Correctness bugs discovered
later require a new baseline patch version, a documented reason and rerunning
both reference/candidate experiments. Do not compare a reduced-function candidate
against it as though the result were a pure optimization.

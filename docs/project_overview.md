# Project overview

The interconnect routes transactions from two masters to two slave windows:
S0 `0x00000000–0x0000FFFF`, S1 `0x00010000–0x0001FFFF`.
It decodes addresses, reserves capacity, arbitrates each slave/direction,
buffers channels, routes responses using extended IDs and completes rejected
requests with defined error responses. Testbench endpoints model memory;
the project does not include a CPU, DMA or production memory macro.

```mermaid
flowchart LR
  M0[Master 0] --> T[Per-master admission]
  M1[Master 1] --> T
  T --> W[Registered write path + arbitration]
  T --> R[Registered read path + arbitration]
  W --> S0[Slave 0]
  W --> S1[Slave 1]
  R --> S0
  R --> S1
```

All four variants retain AW/W/B/AR/R, AXI3 WID, 32/128-bit widths, 16 WSTRB bits,
2-bit local/3-bit extended IDs, aligned full-width one/two-beat INCR success,
backpressure, byte-scoreboard checks, error completion and coordinated synchronous reset.

| Design | Change | Contract |
|---|---|---|
| Original baseline | original frozen source | one read OR write per master |
| Address-check simplification | equivalent narrower legality check | original capacity/order |
| Slave reuse | faster handoff + earlier slave release | original capacity; buffered response retained after slave release |
| Parallel read/write | additionally separate read/write admission | one read AND one write per master; one per direction |

The changes accumulate; see [four designs explained](design_versions.md) for
examples, command names and the historical profile-number lookup. Address-check
simplification changes how legality is computed, not which requests are legal.
Faster handoff removes avoidable scheduling gaps. Earlier release allows another master to use a
slave after capturing the old final response, even if the original master stalls
that response. Separate admission slots admit independent read/write traffic concurrently.
A dependent read must wait for the write **B handshake before asserting ARVALID**.
Parallel benchmark streams use disjoint addresses; no implicit cross-direction
memory ordering is promised. Sources hold VALID/payload until handshake, slave
models honor the AW-first endpoint contract, and reset explicitly aborts accepted
traffic instead of silently calling it completed.

Read [final comparison](final_comparison.md), then [repository guide](repository_guide.md).

# Baseline v1 Architecture

The fabric is a registered streaming switch. It does not collect an entire
burst before forwarding or contain the external masters/slaves themselves.

```text
2 master AXI3 links (2-bit IDs)
        |
axi_interconnect_if_top: stateless interface/record adapter
        |
axi_interconnect_top
  |-- shared axi_master_tracker: one total transaction per master,
  |                             fair read/write admission
  |-- axi_read_path
  |     |-- two saved AR slots and two one-beat R registers
  |     |-- two decoders and two retained-owner read arbiters
  |     |-- per-slave ADDRESS -> DATA -> DRAIN state
  |     `-- per-master read error response generation
  `-- axi_write_path
        |-- two saved AW slots, two W registers and two B registers
        |-- two decoders and two retained-owner write arbiters
        |-- per-slave ADDRESS -> DATA -> RESPONSE -> DRAIN state
        `-- per-master error W draining and B generation
        |
2 slave AXI3 links (3-bit IDs)
```

The record core is also usable directly. Buffers live inside the paths rather
than separate generic FIFO modules. Each buffer's full flag is registered. The
baseline deliberately has no fall-through, pop-and-refill or bypass logic.
Consequently one buffer can move at most one beat every two clocks. Independent
master buffers and slave slots still allow concurrent traffic.

The tracker reserves a direction, then upstream READY allows its address to be
captured. A decoder classifies the saved address. A legal request competes for
its real-slave slot; a rejected request uses its own internal error responder.
The selected slave sees an address composed solely from stored address/owner.

Write data moves master -> W register -> selected slave after downstream AW.
Write responses move slave -> B register -> master. Read data moves slave -> R
register -> master. A slave-side final response handshake only fills a register;
it does not free ownership. DRAIN retains ownership until that final response
actually reaches the master. The same completion clears the saved address and
tracker reservation and rotates arbitration preferences.

Both real-slave read/write directions can be active concurrently for different
masters. Per-master slots plus the shared tracker prevent a second transaction,
including one targeting the other slave while the first response is buffered.
Read/write direction fairness and inter-master slot fairness are separate policies.

All external payload/VALID/READY outputs have registered-state dependencies only,
except reset gating. Simulation checks between-edge isolation; generic synthesis
also walks the flattened netlist backward from every output, stopping at flip-flop
Q pins, and allows only rst_n as a direct external dependency.

See [the integration guide](read_write_design_and_integration.md) for wiring and
cycle timing, and [the comparison procedure](baseline_comparison.md) for baseline
preservation. VLSI timing closure and technology-mapped PPA remain separate work.

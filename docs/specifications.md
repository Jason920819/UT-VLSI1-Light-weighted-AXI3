# AXI3 Interconnect Specifications

## Confirmed Project Scope
- 2 Masters
- 2 Slaves
- AXI3 protocol subset
- Five AXI channels: AW, W, B, AR, R
- VALID/READY handshaking
- Backpressure support
- 1- or 2-beat INCR bursts
- At most one outstanding transaction per master

## Proposed Specifications
- Address width: 32 bits
- Data width: 32 bits
- Master transaction ID width: 2 bits
- Slave-side transaction ID width: 3 bits
- Arbitration: Fixed priority
- Clock domain: Single clock
- Reset: Active-low synchronous
- Write data interleaving: Not supported

## Open Decisions
- Whether read and write can overlap per master
- Exact address map
- Unsupported transaction handling
- Sideband signal support
- Detailed AXI channel timing assumptions
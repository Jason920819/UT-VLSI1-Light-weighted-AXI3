# AXI3 Interconnect Architecture

## Overview
A lightweight 2-master, 2-slave AXI3 interconnect.

## Main Components

- Address Decoder
- Read Subsystem
- Write Subsystem
- Arbitration Logic
- Master Transaction Tracker

## Read Subsystem
Handles AR and R channels.

## Write Subsystem
Handles AW, W, and B channels.

## Baseline Architecture
- Fixed-priority arbitration (proposed)
- Per-slave read/write transaction tracking
- No additional pipeline stages (proposed)

## Open Questions
- Final arbitration ownership rules
- Read/write concurrency policy
- Response routing and transaction completion
# Verification Plan

## Basic Tests
- Single master read
- Single master write
- Master 0 accessing Slave 0
- Master 1 accessing Slave 1

## Arbitration Tests
- Two masters requesting the same slave
- Concurrent requests to different slaves

## Protocol Tests
- VALID/READY backpressure
- 1-beat INCR burst
- 2-beat INCR burst
- Transaction ID preservation
- Correct response routing

## Success Criteria
- All supported transactions complete correctly
- No lost or duplicated transactions
- No responses routed to the wrong master
- Correct data and response IDs
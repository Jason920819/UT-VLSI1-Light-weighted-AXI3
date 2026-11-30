# PPA comparison: lightweight AXI3 interconnect optimizations

Synopsys DC T-2022.03 `compile_ultra -no_autoungroup`, library `gscl45nm.db`, typical corner; I/O delay 0.2 x period on all data ports; ideal clock, no wire-load model. Minimum period found by bisection between 1.000 ns and 0.25 ns (resolution 0.05 ns) using DC's MET/VIOLATED label; every design is evaluated at the same trial periods. Power is DC's vectorless `report_power` (default switching activity) at a common 1 ns clock.

## Design steps

| Step | Design | Change from previous step | Source |
|---|---|---|---|
| A | Original baseline | Single one-beat W/R register per master (1 beat per 2 cycles); bursts of 1-2 beats. | 14a7952 (baseline-v1 RTL) |
| B | Skid buffer, 2-beat | W/R registers replaced by a two-entry skid buffer with registered READY (1 beat/cycle). | b99534c without the burst-length change |
| C | Skid buffer, 16-beat | Successful bursts extended to the AXI3 limit of 16 beats. | b99534c |
| D | Pointer FIFO, data reset | Skid buffer replaced by a two-entry pointer FIFO whose free slot loads every cycle. | 544d0db (its default: data reset on) |
| E | Pointer FIFO, no data reset | FIFO data registers no longer reset; only valid flags and pointers do. | 544d0db with +define+AXI_NO_DATA_RESET |
| F | FIFO + registered legality | Burst-legality check registered at address capture instead of recomputed from address_q. | 2f22eb6 |

## Results without clock gating

| Step | Design | Min period (ns) | Fails at (ns) | Fmax (MHz) | Area at min period | Area at 1 ns | Sequential cells | Power at 1 ns (mW) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| A | Original baseline | **0.485** | 0.438 | 2,062 | 19,078 | 18,800 | 824 | 12.49 |
| B | Skid buffer, 2-beat | **0.578** | 0.531 | 1,730 | 28,200 | 29,213 | 1392 | 20.84 |
| C | Skid buffer, 16-beat | **0.578** | 0.531 | 1,730 | 28,378 | 29,055 | 1392 | 20.78 |
| D | Pointer FIFO, data reset | **0.485** | 0.438 | 2,062 | 31,044 | 31,178 | 1400 | 21.83 |
| E | Pointer FIFO, no data reset | **0.485** | 0.438 | 2,062 | 30,565 | 30,971 | 1400 | 21.72 |
| F | FIFO + registered legality | **0.485** | 0.438 | 2,062 | 30,352 | 30,534 | 1404 | 21.69 |

## Results with clock gating

| Step | Design | Min period (ns) | Fails at (ns) | Fmax (MHz) | Area at min period | Area at 1 ns | Sequential cells | Power at 1 ns (mW) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| A | Original baseline | **0.531** | 0.485 | 1,883 | 15,558 | 16,187 | 842 | 11.98 |
| B | Skid buffer, 2-beat | not run |  |  |  |  |  |  |
| C | Skid buffer, 16-beat | **0.578** | 0.531 | 1,730 | 25,097 | 26,568 | 1414 | 18.92 |
| D | Pointer FIFO, data reset | **0.531** | 0.485 | 1,883 | 25,689 | 26,954 | 1422 | 24.86 |
| E | Pointer FIFO, no data reset | **0.531** | 0.485 | 1,883 | 22,989 | 23,955 | 1422 | 17.93 |
| F | FIFO + registered legality | **0.485** | 0.438 | 2,062 | 23,436 | 24,020 | 1426 | 17.86 |

## Change at each step (vs. previous step, same gating)

### Without clock gating

| Step | Min period | Area at min period | Area at 1 ns | Power at 1 ns |
|---|---:|---:|---:|---:|
| A -> B | +0.093 ns (+19.2%) | +9,122 (+47.8%) | +10,413 (+55.4%) | +8.34 mW (+66.8%) |
| B -> C | +0.000 ns (+0.0%) | +178 (+0.6%) | -157 (-0.5%) | -0.06 mW (-0.3%) |
| C -> D | -0.093 ns (-16.1%) | +2,666 (+9.4%) | +2,123 (+7.3%) | +1.05 mW (+5.1%) |
| D -> E | +0.000 ns (+0.0%) | -479 (-1.5%) | -207 (-0.7%) | -0.11 mW (-0.5%) |
| E -> F | +0.000 ns (+0.0%) | -213 (-0.7%) | -437 (-1.4%) | -0.04 mW (-0.2%) |

### With clock gating (step B was not gated; C is compared with A)

| Step | Min period | Area at min period | Area at 1 ns | Power at 1 ns |
|---|---:|---:|---:|---:|
| A -> C | +0.047 ns (+8.9%) | +9,539 (+61.3%) | +10,380 (+64.1%) | +6.94 mW (+57.9%) |
| C -> D | -0.047 ns (-8.1%) | +593 (+2.4%) | +386 (+1.5%) | +5.94 mW (+31.4%) |
| D -> E | +0.000 ns (+0.0%) | -2,701 (-10.5%) | -2,998 (-11.1%) | -6.92 mW (-27.9%) |
| E -> F | -0.046 ns (-8.7%) | +448 (+1.9%) | +64 (+0.3%) | -0.07 mW (-0.4%) |

## Cumulative change vs. the original

### Ungated vs. ungated original (A)

| Step | Design | Min period | Area at min period | Area at 1 ns | Power at 1 ns |
|---|---|---:|---:|---:|---:|
| B | Skid buffer, 2-beat | +0.093 ns (+19.2%) | +9,122 (+47.8%) | +10,413 (+55.4%) | +8.34 mW (+66.8%) |
| C | Skid buffer, 16-beat | +0.093 ns (+19.2%) | +9,300 (+48.7%) | +10,256 (+54.6%) | +8.29 mW (+66.3%) |
| D | Pointer FIFO, data reset | +0.000 ns (+0.0%) | +11,966 (+62.7%) | +12,378 (+65.8%) | +9.34 mW (+74.7%) |
| E | Pointer FIFO, no data reset | +0.000 ns (+0.0%) | +11,487 (+60.2%) | +12,171 (+64.7%) | +9.23 mW (+73.9%) |
| F | FIFO + registered legality | +0.000 ns (+0.0%) | +11,274 (+59.1%) | +11,734 (+62.4%) | +9.20 mW (+73.6%) |

### Gated vs. gated original (A + gating)

| Step | Design | Min period | Area at min period | Area at 1 ns | Power at 1 ns |
|---|---|---:|---:|---:|---:|
| C | Skid buffer, 16-beat | +0.047 ns (+8.9%) | +9,539 (+61.3%) | +10,380 (+64.1%) | +6.94 mW (+57.9%) |
| D | Pointer FIFO, data reset | +0.000 ns (+0.0%) | +10,131 (+65.1%) | +10,767 (+66.5%) | +12.87 mW (+107.4%) |
| E | Pointer FIFO, no data reset | +0.000 ns (+0.0%) | +7,430 (+47.8%) | +7,768 (+48.0%) | +5.95 mW (+49.6%) |
| F | FIFO + registered legality | -0.046 ns (-8.7%) | +7,878 (+50.6%) | +7,833 (+48.4%) | +5.88 mW (+49.1%) |

## Workload performance at each design's minimum period

Benchmark cycles from the VCS deterministic benchmark (16 write/read pairs, one master, no stalls) multiplied by the design's minimum period. Streaming uses the longest burst the design supports. Energy per burst beat = power at 1 ns x cycles per beat x 1 ns.

### Without clock gating

| Step | Design | Clock (ns) | Cycles per burst beat | ns per burst beat | Longest burst | Streaming ns/beat | Streaming B/ns | 1-beat benchmark (ns) | 2-beat benchmark (ns) | Energy per burst beat (pJ) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| A | Original baseline | 0.485 | 2 | 0.970 | 2 | 2.546 | 6.3 | 131.9 | 163.0 | 25.0 |
| B | Skid buffer, 2-beat | 0.578 | 1 | 0.578 | 2 | 2.745 | 5.8 | 157.2 | 175.7 | 20.8 |
| C | Skid buffer, 16-beat | 0.578 | 1 | 0.578 | 16 | 0.849 | 18.8 | 157.2 | 175.7 | 20.8 |
| D | Pointer FIFO, data reset | 0.485 | 1 | 0.485 | 16 | 0.712 | 22.5 | 131.9 | 147.4 | 21.8 |
| E | Pointer FIFO, no data reset | 0.485 | 1 | 0.485 | 16 | 0.712 | 22.5 | 131.9 | 147.4 | 21.7 |
| F | FIFO + registered legality | 0.485 | 1 | 0.485 | 16 | 0.712 | 22.5 | 131.9 | 147.4 | 21.7 |

### With clock gating

| Step | Design | Clock (ns) | Cycles per burst beat | ns per burst beat | Longest burst | Streaming ns/beat | Streaming B/ns | 1-beat benchmark (ns) | 2-beat benchmark (ns) | Energy per burst beat (pJ) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| A | Original baseline | 0.531 | 2 | 1.062 | 2 | 2.788 | 5.7 | 144.4 | 178.4 | 24.0 |
| C | Skid buffer, 16-beat | 0.578 | 1 | 0.578 | 16 | 0.849 | 18.8 | 157.2 | 175.7 | 18.9 |
| D | Pointer FIFO, data reset | 0.531 | 1 | 0.531 | 16 | 0.780 | 20.5 | 144.4 | 161.4 | 24.9 |
| E | Pointer FIFO, no data reset | 0.531 | 1 | 0.531 | 16 | 0.780 | 20.5 | 144.4 | 161.4 | 17.9 |
| F | FIFO + registered legality | 0.485 | 1 | 0.485 | 16 | 0.712 | 22.5 | 131.9 | 147.4 | 17.9 |

## Current design (F + gating) vs. original

| Metric | Original | Original + gating | F + gating | vs. original | vs. original + gating |
|---|---:|---:|---:|---:|---:|
| Min period (ns) | 0.485 | 0.531 | 0.485 | +0.0% | -8.7% |
| Area at min period | 19,078 | 15,558 | 23,436 | +22.8% | +50.6% |
| Power at 1 ns (mW) | 12.49 | 11.98 | 17.86 | +43.0% | +49.1% |
| ns per burst beat | 0.970 | 1.062 | 0.485 | -50.0% | -54.3% |
| Streaming B/ns (longest burst) | 6.3 | 5.7 | 22.5 | +257.4% | +291.3% |
| 1-beat benchmark (ns) | 131.9 | 144.4 | 131.9 | +0.0% | -8.7% |
| 2-beat benchmark (ns) | 163.0 | 178.4 | 147.4 | -9.5% | -17.4% |
| Energy per burst beat (pJ) | 25.0 | 24.0 | 17.9 | -28.5% | -25.5% |

## Critical path at each minimum period

### Without clock gating

| Step | Min period (ns) | Startpoint | Endpoint |
|---|---:|---|---|
| A | 0.485 | `u_read/g_slave[1].u_arbiter/valid_q_reg` | `u_read/r_q_reg[1][data][63]` |
| B | 0.578 | `u_write/has_q_reg[0]` | `u_tracker/state_q_reg[0][0]` |
| C | 0.578 | `u_write/address_q_reg[0][addr][25]` | `u_write/g_decode[0].u_w_buffer/head_q_reg[3]` |
| D | 0.485 | `s_rsp_i[1][rvalid]` | `u_read/g_decode[1].u_r_buffer/g_entry[0].data_q_reg[0]` |
| E | 0.485 | `u_read/g_decode[0].u_r_buffer/rptr_q_reg` | `m_rsp_o[0][r][data][0]` |
| F | 0.485 | `u_read/phase_q_reg[0][0]` | `u_read/g_decode[1].u_r_buffer/wptr_q_reg` |

### With clock gating

| Step | Min period (ns) | Startpoint | Endpoint |
|---|---:|---|---|
| A | 0.531 | `u_write/phase_q_reg[1][0]` | `u_write/clk_gate_input_left_q_reg[0]/latch` |
| C | 0.578 | `u_write/address_q_reg[0][addr][29]` | `u_write/clk_gate_bbad_q_reg_0/latch` |
| D | 0.531 | `u_write/address_q_reg[1][addr][17]` | `u_write/clk_gate_input_left_q_reg[1]/latch` |
| E | 0.531 | `u_write/address_q_reg[1][len][0]` | `u_write/clk_gate_bbad_q_reg/latch` |
| F | 0.485 | `u_write/g_slave[1].u_arbiter/valid_q_reg` | `u_write/clk_gate_input_left_q_reg[1]/latch` |

## Limitations

- True minimum periods lie between the *Fails at* and *Min period* values; differences smaller than one bisection step (about 0.05 ns) are not resolved.
- Ideal clock and no wire load make absolute Fmax optimistic; compare designs relatively.
- Power uses default switching activity, so it scales mainly with flip-flop count and does not reflect real traffic; the gated data-reset FIFO (D) is penalized because reset is modeled as toggling. Clock-tree power is not included.
- Clock-gated netlists are inserted by DC and have not been simulated or formally checked. Their sequential-cell counts include DC's clock-gating latches (one per gated register group).
- All RTL steps pass the full VCS suite (controls, isolation, 5 seeds, 7 fault checks, benchmark).

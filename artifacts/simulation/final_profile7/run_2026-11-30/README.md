# final_profile7 representative simulation waves

New run/export ID: `run_2026-11-30`; VCS RTL simulation, seed 1. Source commit `3a90aea52bf7bd52c296196f7f0b350dada4011f`, explicit profile 7. Generated testbench hash matches the verified November 28 harness. Checks, scoreboard and assertions stay enabled. Dump on/off events and benchmark counts match exactly; the seven common workload metrics also match the historical result. These are newly generated explanation waves, not historical trace files.

## Normal 2Beat

Two-beat write followed by read; AWLEN/ARLEN=1, two handshaken data beats, LAST on the second beat. WSTRB readback is checked by the unchanged byte scoreboard.

![Actual normal_2beat waveform](normal_2beat.png)

[Portable VCD](normal_2beat.vcd) · [GTKWave signal setup](normal_2beat.gtkw)

## Contention

Both masters offer traffic to slave 0. Observe pending VALID, registered ownership and alternating progress; green dots mark accepted transfers.

![Actual contention waveform](contention.png)

[Portable VCD](contention.vcd) · [GTKWave signal setup](contention.gtkw)

## Backpressure

The common benchmark uses bounded independent source/endpoint delays. Amber crosses mark sampled VALID without READY. Buffered payload remains stable until consumed.

![Actual backpressure waveform](backpressure.png)

[Portable VCD](backpressure.vcd) · [GTKWave signal setup](backpressure.gtkw)

## Parallel Rw

The same master offers independent read and write streams to slave 0. Profile 7 may hold both has_q bits for M0; baseline/profile 0/profile 3 serialize. Addresses are independent, so this is not a read-after-write visibility test.

![Actual parallel_rw waveform](parallel_rw.png)

[Portable VCD](parallel_rw.vcd) · [GTKWave signal setup](parallel_rw.gtkw)

The PNGs are deterministic renders of actual VCD samples, not hand-drawn timing diagrams. Time is relative to each selected window; `windows.json` records original picosecond offsets. Data images show low 16 bits; VCD retains full data/IDs/address/strobes and both masters. Internal owner, owned, has_q and response-buffer flags are included. Use `gtkwave normal_2beat.vcd normal_2beat.gtkw`, or import the VCD into a workstation viewer. GTKWave itself was not installed on this LRC host; the VCD parser/renderer and image inspection were used here.

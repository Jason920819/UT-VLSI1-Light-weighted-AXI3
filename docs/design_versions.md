# Four designs explained

Use the descriptive names below in discussions and new commands. The selected
final design is **Parallel read/write**. Each optimized design includes the
changes above it; these are not four independent RTL directory copies.

| Design | Recommended command name | What changes | Per-master capacity |
|---|---|---|---|
| Original baseline | `baseline` | frozen original reference | one read OR one write |
| Address-check simplification | `address_check` | simpler equivalent address-legality logic | one read OR one write |
| Slave reuse | `slave_reuse` | faster handoff and earlier release after response capture | one read OR one write |
| Parallel read/write | `parallel_rw` | separate read/write admission slots | one read AND one write; at most one per direction |

## What each improvement does

**Address-check simplification** does not add a missing check. The baseline
already checks mapping, length, size, burst, alignment and boundaries. It computes
a widened last-byte address, then checks overflow and page/window boundaries.
For the existing aligned 16-byte, one/two-beat INCR subset, the optimized check
rejects a two-beat request starting at page offset `0xFF0` directly. A request at
`0xFE0` ends at `0xFFF` and is allowed; a two-beat request at `0xFF0` ends at
`0x100F` and is rejected. Other checks remain. This simplifies combinational
logic without adding capacity or removing transaction cycles. See
[the implementation](../rtl/common/axi3_pkg.sv) and the historical
[address-equivalence test](../flow/lrc/tb_address_equivalence.sv).

**Slave reuse** adds faster handoff (formerly FAST) and earlier release (EARLY).
When a final response has entered the existing buffer, the slave can serve
another master while the original master is still stalling its buffered response.
The original master still has only one total transaction slot. Control prevents
reissuing the old address. The measured paired change costs about 0.31% cell area
and two FFs versus Address-check simplification; its measured setup slack improves.

**Parallel read/write** adds independent admission (formerly SPLIT). Each master
can have one read and one write in flight together. A second request in the same
direction is blocked. This adds in-flight combinations to verify; it does not
provide arbitrary multi-ID reordering or deep queues. Independent benchmark
streams use disjoint addresses. A read that depends on a write must wait for the
write response handshake before asserting its read request.

All four keep 32-bit addresses, 128-bit data, byte strobes and successful
one/two-beat INCR transfers. None of these names enables longer bursts.

## Use names in commands

```bash
python3 scripts/variant.py describe parallel_rw
python3 scripts/variant.py build parallel_rw --output /tmp/axi3-parallel-build-new
python3 scripts/variant.py test slave_reuse --seeds 1 7 42 2026 920819 --output /tmp/axi3-reuse-test-new
python3 scripts/variant.py implementation address_check --output /tmp/axi3-address-ppa-new
python3 scripts/export_waveforms.py parallel_rw --output /tmp/axi3-parallel-waves-new
python3 scripts/render_waveforms.py --variant parallel_rw --input /tmp/axi3-parallel-waves-new --output /tmp/axi3-parallel-images-new
```

`describe` requires no simulator; other actions require their documented LRC
tools/licenses or renderer dependencies. Use fresh output directories. Each alias
selects the same pinned source, compile define and checks as its legacy name.

## Legacy identifiers

| Descriptive name | Accepted old command / directory ID | Historical result key | Internal define |
|---|---|---|---|
| Original baseline | `baseline` | `baseline` | original source; an unused `AXI3_ARCH_PROFILE=0` is passed by the wrapper |
| Address-check simplification | `address_opt` | `A`, `p0`, A/profile 0 | `AXI3_ARCH_PROFILE=0` |
| Slave reuse | `fast_early` | `p3`, A/profile 3 | `AXI3_ARCH_PROFILE=3` |
| Parallel read/write | `final_profile7` | `p7`, A/profile 7 | `AXI3_ARCH_PROFILE=7` |

Historical `A` means the address-optimized source; profile values are a bit mask:
bit 0 = faster handoff, bit 1 = earlier release, bit 2 = independent read/write.
They are feature combinations, not version rankings. Other values appear in the
older eight-configuration exploration but are not additional selected final designs.

The original baseline and Address-check simplification are different sources even
though the wrapper passes a zero-valued define to both. A bare build of current
RTL defaults to Address-check simplification, not Original baseline or the final
parallel design. Prefer the selector rather than remembering defines.

Old command names, manifest filenames, historical branches, numeric result keys
and artifact directories remain valid. Dated reports, measured JSON/CSV, waveform
samples, layout images, source hashes and baseline tags are preserved. The naming
update does not rerun or relabel historical measurements.

Read [the comparison](final_comparison.md) for gains and regressions. Mixed traffic
improves; pure reads/writes do not. SDF timing simulation has not passed.

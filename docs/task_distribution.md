# Task Distribution

Status: Proposed - Pending Team Agreement. Members A-D are roles, not assigned people.

| Role | Files / ownership | Implementation and review obligations |
| --- | --- | --- |
| Member A: Read subsystem | rtl/read/axi_read_path.sv | AR/R routing, read slot metadata/beat count, ID restore, read accept/done, read unit tests |
| Member B: Write subsystem | rtl/write/axi_write_path.sv | AW/W/B routing, retained WID/owner, WLAST/count, B timing, write accept/done, write unit tests |
| Member C: Shared control/integration | rtl/common/axi3_pkg.sv, axi_addr_decoder.sv, axi_arbiter.sv, axi_master_tracker.sv; rtl/axi_interconnect_top.sv | Package and map, sticky arbiter, shared admission, explicit top wiring, interface review |
| Member D: Verification/physical design | tb/, scripts/, docs/verification_plan.md | Drivers, monitors, slave models, scoreboard, regression, later synthesis/timing/area scripts |

Member A owns each read slave slot; Member B owns each write slave slot. Member C
owns the single tracker that enforces a total read-or-write limit per master.
Paths generate handshake pulses; tracker consumes them; paths generate per-slot
release from the same final response event. Shared arbiter changes require review
by A and B. Package/type changes require all interface consumers to review.

## Integration milestones

1. Agree all Proposed decisions in specifications.md; keep docs/package synchronized.
2. Implement decoder/arbiter/tracker and their meaningful control tests.
3. Implement each path with retained ownership and protocol assertions.
4. Integrate both paths; prove simultaneous AW/AR cannot double-admit a master.
5. Complete directed/random verification before synthesis or optimization reports.

This PR completes declarations, structural wiring and static checks only. No member's
functional RTL, regression, synthesis, timing or area milestone is complete yet.
All contributors review specs, debug integration and compare later baseline/optimized
implementations. Keep source comments and project documentation in English.

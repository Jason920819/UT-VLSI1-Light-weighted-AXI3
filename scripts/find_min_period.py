"""Find the shortest clock period at which axi_interconnect_top meets setup
timing after Design Compiler synthesis, by bisection on the clock constraint.

Usage (Python 3.6+):
    python3 scripts/find_min_period.py NAME [--rtl-root DIR] [--start 1.0] [--lo 0.25]
                                            [--resolution 0.05] [--mode compile_ultra]

Each trial re-synthesizes the design with scripts/dc_synth.tcl at a new period,
because DC restructures logic for tighter constraints and the I/O delays are a
fixed fraction of the period, so "period minus slack" from a relaxed run is not
a usable estimate. The search bisects between --lo (assumed failing) and
--start (must pass); widen them if the design moves outside that range.

Output: <runs-dir>/<NAME>/  (default runs-dir build/dc_runs)
    trials/<period>ns/   DC reports for each trial (netlists kept only for the best)
    min_period.md        table of trials and the result
    min_period.json      the same data
"""
import argparse
import json
from pathlib import Path
import shutil
import sys
import types

sys.path.insert(0, str(Path(__file__).resolve().parent))
import run_dc  # noqa: E402  (reuses the DC launcher and report parsers)


def trial(period, out_root, opts):
    out = out_root / "trials" / "{:.3f}ns".format(period)
    if out.exists():
        shutil.rmtree(str(out))
    args = types.SimpleNamespace(lib=opts.lib, clock_period=period, n_paths=1,
                                 io_delay_frac=opts.io_delay_frac, keep_work=False,
                                 rtl_root=opts.rtl_root, gate_clock=opts.gate_clock,
                                 define=opts.define)
    run = run_dc.run_mode(opts.mode, out, args)
    rec = dict(period=period, dir=str(out), ok=run["ok"], seconds=run["seconds"])
    if run["ok"]:
        qor, area = run_dc.parse_qor(out), run_dc.parse_area(out)
        rec.update(wns=qor["wns"], tns=qor["tns"], area=area["total_cell_area"],
                   critical_path_length=qor["critical_path_length"])
        paths = run_dc.parse_timing(out)
        if paths:
            # Use DC's own MET/VIOLATED label: printed slack is rounded to 0.01
            # ns, so a small violation can print as "-0.00".
            rec.update(startpoint=paths[0]["startpoint"], endpoint=paths[0]["endpoint"],
                       met=paths[0]["status"] == "MET")
        else:
            rec["met"] = qor["wns"] is not None and qor["wns"] >= 0
    else:
        rec["met"] = False
    print("  {:7.3f} ns  WNS {:>7}  area {:>10}  {}".format(
        period, run_dc.fmt(rec.get("wns")), run_dc.fmt(rec.get("area")),
        "MET" if rec["met"] else ("VIOLATED" if run["ok"] else "DC FAILED")), flush=True)
    return rec


def slim(rec):
    """Drop large artifacts from a trial that is not the final answer."""
    d = Path(rec["dir"])
    for f in ("axi_interconnect_top_netlist.v", "axi_interconnect_top.sdc", "check_design.rpt",
              "violators.rpt", "command.log", "default.svf", "filenames.log"):
        p = d / f
        if p.exists():
            p.unlink()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("name", help="output directory name under --runs-dir")
    ap.add_argument("--rtl-root", type=Path, default=run_dc.ROOT)
    ap.add_argument("--runs-dir", type=Path, default=run_dc.ROOT / "build" / "dc_runs")
    ap.add_argument("--start", type=float, default=1.0, help="upper bound, must pass (ns)")
    ap.add_argument("--lo", type=float, default=0.25, help="lower bound, assumed failing (ns)")
    ap.add_argument("--resolution", type=float, default=0.05, help="stop when bracket < this, ns")
    ap.add_argument("--mode", choices=run_dc.MODES, default="compile_ultra")
    ap.add_argument("--io-delay-frac", type=float, default=0.2)
    ap.add_argument("--lib", default=run_dc.DEFAULT_LIB)
    ap.add_argument("--define", action="append", default=[], metavar="MACRO",
                    help="extra Verilog define (repeatable), e.g. AXI_NO_DATA_RESET")
    ap.add_argument("--gate-clock", action="store_true",
                    help="latch-based clock gating instead of hold muxes")
    ap.add_argument("--overwrite", action="store_true")
    opts = ap.parse_args()
    opts.rtl_root = opts.rtl_root.resolve()

    out_root = opts.runs_dir.resolve() / opts.name
    if out_root.exists():
        if not opts.overwrite:
            ap.error("{} exists; pick another name or pass --overwrite".format(out_root))
        shutil.rmtree(str(out_root))
    out_root.mkdir(parents=True)
    print("Searching min period for {} ({}) -> {}".format(opts.rtl_root, opts.mode, out_root),
          flush=True)

    trials = [trial(opts.start, out_root, opts)]
    if not trials[0]["met"]:
        sys.exit("start period {} ns does not meet timing; pass a larger --start".format(opts.start))
    hi, lo = trials[0], opts.lo
    probe = round((hi["period"] + lo) / 2.0, 3)
    while hi["period"] - lo > opts.resolution:
        rec = trial(probe, out_root, opts)
        trials.append(rec)
        if rec["met"]:
            slim(hi)
            hi = rec
        else:
            slim(rec)
            lo = probe
        probe = round((hi["period"] + lo) / 2.0, 3)
        if probe in [t["period"] for t in trials]:
            break

    result = dict(rtl_root=str(opts.rtl_root), mode=opts.mode, io_delay_frac=opts.io_delay_frac,
                  gate_clock=opts.gate_clock, defines=opts.define,
                  library=opts.lib, start_period=opts.start, start_wns=trials[0]["wns"],
                  min_period=hi["period"], failing_bound=lo,
                  resolution=opts.resolution, area_at_min=hi["area"],
                  area_at_start=trials[0]["area"], best_dir=hi["dir"], trials=trials)
    (out_root / "min_period.json").write_text(json.dumps(result, indent=2) + "\n")
    L = ["# Minimum clock period: {}".format(opts.name), "",
         "| Item | Value |", "|---|---|",
         "| Flow | `{}`{}{} |".format(opts.mode, " + clock gating" if opts.gate_clock else "",
                                     "".join(" + `{}`".format(d) for d in opts.define)),
         "| Min passing period | **{:.3f} ns** ({:.0f} MHz) |".format(hi["period"], 1000 / hi["period"]),
         "| Fails at | {:.3f} ns{} |".format(lo, "" if any(
             not t["met"] for t in trials) else " (assumed lower bound, not tested)"),
         "| Area at min period | {} |".format(run_dc.fmt(hi["area"])),
         "| Area at {:g} ns | {} |".format(opts.start, run_dc.fmt(trials[0]["area"])),
         "| Critical path at min | `{}` -> `{}` |".format(hi.get("startpoint"), hi.get("endpoint")),
         "", "## Trials", "",
         "| Period (ns) | WNS (ns) | Area | Result |", "|---:|---:|---:|---|"]
    for t in sorted(trials, key=lambda t: t["period"]):
        L.append("| {:.3f} | {} | {} | {} |".format(
            t["period"], run_dc.fmt(t.get("wns")), run_dc.fmt(t.get("area")),
            "MET" if t["met"] else "VIOLATED"))
    (out_root / "min_period.md").write_text("\n".join(L) + "\n")
    print("\n".join(L))


if __name__ == "__main__":
    main()

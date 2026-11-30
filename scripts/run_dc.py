"""Synthesize axi_interconnect_top with Design Compiler using both `compile` and
`compile_ultra`, then summarize area (whole design and per module) and the N
worst setup paths for each.

Usage (from anywhere; Python 3.6+):
    python3 scripts/run_dc.py NAME N [--clock-period NS] [--runs-dir DIR] [--overwrite]

Each invocation creates a run directory named NAME:
    <runs-dir>/<NAME>/
        compile/          raw DC reports, log, netlist, SDC for plain compile
        compile_ultra/    the same for compile_ultra
        summary.md        readable comparison (open with VS Code Markdown preview)
        summary.json      the same numbers in machine-readable form
        run_info.txt      date, library, script arguments, git commit, DC version
<runs-dir>/latest is a symlink to the newest run.

dc_shell is taken from PATH, or loaded with `module load synopsys/2022` when it
is not on PATH. The flow itself is scripts/dc_synth.tcl.
"""
import argparse
import datetime
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
TCL = ROOT / "scripts" / "dc_synth.tcl"
TOP = "axi_interconnect_top"
DEFAULT_LIB = "/home/ecelrc/students/myang3/vlsi1_24/lab3/gscl45nm.db"
MODES = ("compile", "compile_ultra")
FLOAT = r"(-?\d+(?:\.\d+)?)"


# --------------------------------------------------------------------------- run
def dc_command(tcl):
    if shutil.which("dc_shell"):
        return ["dc_shell", "-f", str(tcl)]
    module = os.environ.get("DC_MODULE", "synopsys/2022")
    return ["bash", "-lc", 'module load {} >/dev/null 2>&1 && exec dc_shell -f "{}"'
            .format(module, tcl)]


def run_mode(mode, out, args):
    out.mkdir(parents=True)
    env = dict(os.environ, RTL_ROOT=str(args.rtl_root), DC_OUT=str(out), DC_LIB=args.lib,
               DC_MODE=mode, CLK_PERIOD=str(args.clock_period), N_PATHS=str(args.n_paths),
               IO_DELAY_FRAC=str(args.io_delay_frac),
               DC_GATE_CLOCK="1" if getattr(args, "gate_clock", False) else "0",
               DC_DEFINES=" ".join(getattr(args, "define", None) or []))
    print("[{}] running dc_shell ...".format(mode), flush=True)
    start = datetime.datetime.now()
    with open(str(out / "dc.log"), "w") as log:
        proc = subprocess.run(dc_command(TCL), cwd=str(out), env=env,
                              stdout=log, stderr=subprocess.STDOUT)
    secs = (datetime.datetime.now() - start).total_seconds()
    text = (out / "dc.log").read_text(errors="replace")
    errors = sorted(set(l.strip() for l in text.splitlines() if l.startswith("Error")))
    ok = proc.returncode == 0 and "DC_FLOW_DONE" in text
    if not args.keep_work:
        shutil.rmtree(str(out / "work"), ignore_errors=True)
    print("[{}] {} in {:.0f}s".format(mode, "done" if ok else "FAILED", secs), flush=True)
    return dict(ok=ok, returncode=proc.returncode, seconds=round(secs, 1), errors=errors,
                version=first_match(r"Version\s+(\S+)\s+for", text))


# ------------------------------------------------------------------------- parse
def first_match(pattern, text, cast=str):
    m = re.search(pattern, text)
    return cast(m.group(1)) if m else None


def read(path):
    return path.read_text(errors="replace") if path.exists() else ""


def parse_area(out):
    t = read(out / "area.rpt")
    keys = {"total_cell_area": r"Total cell area:\s*" + FLOAT,
            "combinational_area": r"Combinational area:\s*" + FLOAT,
            "noncombinational_area": r"Noncombinational area:\s*" + FLOAT,
            "buf_inv_area": r"Buf/Inv area:\s*" + FLOAT,
            "cells": r"Number of cells:\s*(\d+)",
            "combinational_cells": r"Number of combinational cells:\s*(\d+)",
            "sequential_cells": r"Number of sequential cells:\s*(\d+)",
            "buf_inv_cells": r"Number of buf/inv:\s*(\d+)"}
    return {k: first_match(p, t, float) for k, p in keys.items()}


def parse_qor(out):
    t = read(out / "qor.rpt")
    slacks = [float(s) for s in re.findall(r"Critical Path Slack:\s*" + FLOAT, t)]
    lengths = [float(s) for s in re.findall(r"Critical Path Length:\s*" + FLOAT, t)]
    levels = [float(s) for s in re.findall(r"Levels of Logic:\s*" + FLOAT, t)]
    tns = [float(s) for s in re.findall(r"Total Negative Slack:\s*" + FLOAT, t)]
    nvp = [float(s) for s in re.findall(r"No\. of Violating Paths:\s*" + FLOAT, t)]
    worst = slacks.index(min(slacks)) if slacks else None
    pick = lambda xs: xs[worst] if worst is not None and worst < len(xs) else None
    return dict(wns=pick(slacks), critical_path_length=pick(lengths),
                levels_of_logic=pick(levels), tns=sum(tns) if tns else None,
                violating_paths=sum(nvp) if nvp else None,
                max_cap_violations=first_match(r"Max Cap Violations:\s*(\d+)", t, int),
                max_trans_violations=first_match(r"Max Trans Violations:\s*(\d+)", t, int))


def parse_hier(out):
    # Data rows: instance total percent comb noncomb blackbox design (7 fields,
    # four numeric). Header and "Total" rows do not match that shape.
    rows = []
    for line in read(out / "area_hier.rpt").splitlines():
        tok = line.split()
        if len(tok) == 7:
            try:
                total, pct, comb, noncomb = (float(x) for x in tok[1:5])
            except ValueError:
                continue
            rows.append(dict(instance=tok[0], design=tok[6], total=total, percent=pct,
                             local_comb=comb, local_noncomb=noncomb))
    return rows


LIB_CELL = re.compile(r"^\s+(\S+)\s+\(([A-Z][A-Z0-9_]*)\)\s+" + FLOAT + r"\s+" + FLOAT)


def parse_timing(out):
    paths = []
    blocks = re.split(r"\n(?=\s*Startpoint:)", read(out / "timing.rpt"))
    for b in blocks:
        if "Startpoint:" not in b:
            continue
        start = first_match(r"Startpoint:\s*(\S+)", b)
        end = first_match(r"Endpoint:\s*(\S+)", b)
        start_kind = first_match(r"Startpoint:\s*\S+\s*\(([^)]*)\)", b)
        end_kind = first_match(r"Endpoint:\s*\S+\s*\(([^)]*)\)", b)
        arrival = first_match(r"data arrival time\s+" + FLOAT, b, float)
        required = first_match(r"data required time\s+" + FLOAT, b, float)
        slack_m = re.search(r"slack \((\w+)\)\s+" + FLOAT, b)
        arrival_part = b.split("data arrival time")[0]
        cells = [m.group(1) for m in map(LIB_CELL.match, arrival_part.splitlines()) if m]
        # The endpoint flop's D pin row is not a stage of logic.
        if cells and end and cells[-1].startswith(end + "/"):
            cells = cells[:-1]
        paths.append(dict(startpoint=start, startpoint_type=start_kind, endpoint=end,
                          endpoint_type=end_kind, group=first_match(r"Path Group:\s*(\S+)", b),
                          arrival=arrival, required=required,
                          slack=float(slack_m.group(2)) if slack_m else None,
                          status=slack_m.group(1) if slack_m else None,
                          cells_on_path=len(cells)))
    return paths


POWER_UNITS = {"W": 1e3, "mW": 1.0, "uW": 1e-3, "nW": 1e-6, "pW": 1e-9}


def parse_power(out):
    """Power summary in mW from report_power."""
    t = read(out / "power.rpt")

    def val(label):
        m = re.search(label + r"\s*=\s*" + FLOAT + r"\s*(\w+)", t)
        return float(m.group(1)) * POWER_UNITS.get(m.group(2), float("nan")) if m else None

    p = dict(internal=val("Cell Internal Power"), switching=val("Net Switching Power"),
             dynamic=val("Total Dynamic Power"), leakage=val("Cell Leakage Power"))
    p["total"] = (p["dynamic"] + p["leakage"]
                  if p["dynamic"] is not None and p["leakage"] is not None else None)
    # Per power group "Total Power" column is in dynamic units (mW here).
    unit = POWER_UNITS.get(first_match(r"Dynamic Power Units = 1(\w+)", t) or "mW", 1.0)
    for group in ("register", "combinational", "sequential", "clock_network"):
        m = re.search(r"^" + group + r"\s+\S+\s+\S+\s+\S+\s+" + r"(-?[\d.]+(?:e[-+]?\d+)?)",
                      t, re.M)
        p[group] = float(m.group(1)) * unit if m else None
    return p


def count_violators(out):
    """Return {constraint type: number of violations} from report_constraint."""
    counts, section = {}, None
    for line in read(out / "violators.rpt").splitlines():
        s = line.strip()
        if re.fullmatch(r"[a-z_/]+(\s*\(\w+\))?", s) and not s.startswith("report"):
            section = s
        elif "(VIOLATED" in line and section:
            counts[section] = counts.get(section, 0) + 1
    return counts


# ------------------------------------------------------------------------ report
def fmt(v, digits=2):
    if v is None:
        return "n/a"
    if isinstance(v, float) and v.is_integer() and digits == 0:
        return "{:,}".format(int(v))
    return "{:,.{}f}".format(v, digits) if isinstance(v, float) else str(v)


def delta(a, b):
    if a is None or b is None or a == 0:
        return ""
    return "{:+.1f}%".format(100.0 * (b - a) / abs(a))


def markdown(info, results):
    ok_modes = [m for m in MODES if m in results and results[m]["run"]["ok"]]
    L = ["# DC synthesis: `{}` ({})".format(TOP, info["run"]), ""]
    for m in MODES:
        r = results.get(m)
        if r and not r["run"]["ok"]:
            L += ["> **{} FAILED** (exit {}). See `{}/dc.log`.".format(
                m, r["run"]["returncode"], m)] + ["> `{}`".format(e) for e in r["run"]["errors"][:10]] + [""]

    both = len(ok_modes) == 2
    def metric_table(rows, delta_sects):
        out = ["| Metric | " + " | ".join("`{}`".format(m) for m in ok_modes)
               + (" | ultra vs compile |" if both else " |"),
               "|---|" + "---:|" * (len(ok_modes) + (1 if both else 0))]
        for label, sect, key, d in rows:
            vals = [results[m][sect][key] for m in ok_modes]
            vals = [float(v) if isinstance(v, int) else v for v in vals]
            line = "| {} | ".format(label) + " | ".join(fmt(v, d) for v in vals)
            if both:
                line += " | " + (delta(vals[0], vals[1]) if sect in delta_sects else "")
            out.append(line + " |")
        return out + [""]

    L += ["## Whole design (area in um^2, times in ns)", ""]
    rows = [("Total cell area", "area", "total_cell_area", 2),
            ("Combinational area", "area", "combinational_area", 2),
            ("Noncombinational area", "area", "noncombinational_area", 2),
            ("Buf/Inv area", "area", "buf_inv_area", 2),
            ("Cells", "area", "cells", 0),
            ("Sequential cells", "area", "sequential_cells", 0),
            ("Buf/Inv cells", "area", "buf_inv_cells", 0),
            ("WNS", "qor", "wns", 2),
            ("Critical path logic delay (excl. I/O delay)", "qor", "critical_path_length", 2),
            ("Levels of logic", "qor", "levels_of_logic", 0),
            ("TNS", "qor", "tns", 2),
            ("Violating setup paths", "qor", "violating_paths", 0),
            ("Max-cap DRC violations", "qor", "max_cap_violations", 0),
            ("Max-transition DRC violations", "qor", "max_trans_violations", 0),
            ("Runtime (s)", "run", "seconds", 0)]
    if ok_modes:
        L += metric_table(rows, ("area",))
        L += ["## Power (mW, default switching activity)", ""]
        L += metric_table([("Cell internal", "power", "internal", 4),
                           ("Net switching", "power", "switching", 4),
                           ("Total dynamic", "power", "dynamic", 4),
                           ("Cell leakage", "power", "leakage", 4),
                           ("Total", "power", "total", 4),
                           ("Registers", "power", "register", 4),
                           ("Combinational", "power", "combinational", 4)], ("power",))

    L += ["## Area by module (total includes children; local = this module only)", ""]
    hdr = "| Instance | Module |"
    sep = "|---|---|"
    for m in ok_modes:
        hdr += " `{}` total | % | local |".format(m)
        sep += "---:|---:|---:|"
    if both:
        hdr += " ultra vs compile |"
        sep += "---:|"
    L += [hdr, sep]
    order, by_mode = [], {}
    for m in ok_modes:
        by_mode[m] = {r["instance"]: r for r in results[m]["hierarchy"]}
        for r in results[m]["hierarchy"]:
            if r["instance"] not in order:
                order.append(r["instance"])
    for inst in order:
        depth = inst.count("/")
        any_row = next(by_mode[m][inst] for m in ok_modes if inst in by_mode[m])
        name = "&nbsp;&nbsp;&nbsp;&nbsp;" * depth + "`{}`".format(inst.split("/")[-1])
        design = re.sub(r"_\d+$", "", any_row["design"]) if depth else any_row["design"]
        line = "| {} | {} |".format(name, design)
        totals = []
        for m in ok_modes:
            r = by_mode[m].get(inst)
            totals.append(r["total"] if r else None)
            line += " {} | {} | {} |".format(
                fmt(r["total"]), fmt(r["percent"], 1),
                fmt(r["local_comb"] + r["local_noncomb"])) if r else " n/a | | |"
        if both:
            line += " {} |".format(delta(totals[0], totals[1]))
        L.append(line)
    L.append("")

    for m in ok_modes:
        paths = results[m]["timing"]
        L += ["## Top {} setup paths: `{}`".format(info["n_paths"], m), ""]
        if not paths:
            L += ["No constrained paths reported.", ""]
            continue
        L += ["| # | Slack (ns) | Arrival (ns) | Required (ns) | Cells | Startpoint | Endpoint |",
              "|---:|---:|---:|---:|---:|---|---|"]
        for i, p in enumerate(paths, 1):
            slack = fmt(p["slack"])
            if p["status"] and p["status"] != "MET":
                slack = "**{} ({})**".format(slack, p["status"])
            L.append("| {} | {} | {} | {} | {} | `{}` | `{}` |".format(
                i, slack, fmt(p["arrival"]), fmt(p["required"]), p["cells_on_path"],
                p["startpoint"], p["endpoint"]))
        L.append("")
    return "\n".join(L)


# -------------------------------------------------------------------------- main
def git_desc():
    try:
        rev = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=str(ROOT),
                                      universal_newlines=True).strip()
        dirty = subprocess.check_output(["git", "status", "--porcelain", "--", "rtl"],
                                        cwd=str(ROOT), universal_newlines=True).strip()
        return rev + (" (rtl/ has uncommitted changes)" if dirty else "")
    except (OSError, subprocess.CalledProcessError):
        return "unknown"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("name", help="run name; the run directory is <runs-dir>/<name>")
    ap.add_argument("n_paths", type=int, help="number of worst setup paths to report")
    ap.add_argument("--clock-period", type=float, default=10.0, help="ns (default 10)")
    ap.add_argument("--io-delay-frac", type=float, default=0.2,
                    help="input/output delay as a fraction of the period (default 0.2)")
    ap.add_argument("--lib", default=os.environ.get("DC_LIB", DEFAULT_LIB), help=".db library")
    ap.add_argument("--runs-dir", type=Path, default=ROOT / "build" / "dc_runs",
                    help="parent directory for run dirs (default build/dc_runs)")
    ap.add_argument("--rtl-root", type=Path, default=ROOT,
                    help="directory containing rtl/files.f to synthesize (default: this repo)")
    ap.add_argument("--define", action="append", default=[], metavar="MACRO",
                    help="extra Verilog define for synthesis (repeatable), e.g. AXI_NO_DATA_RESET")
    ap.add_argument("--gate-clock", action="store_true",
                    help="let DC replace hold muxes with latch-based clock gating")
    ap.add_argument("--overwrite", action="store_true",
                    help="replace an existing run directory with the same name")
    ap.add_argument("--modes", nargs="+", choices=MODES, default=list(MODES))
    ap.add_argument("--keep-work", action="store_true", help="keep DC WORK libraries")
    args = ap.parse_args()
    if args.n_paths < 1:
        ap.error("N must be >= 1")
    if not Path(args.lib).exists():
        ap.error("library not found: " + args.lib)
    if not re.fullmatch(r"[\w.-]+", args.name) or args.name in (".", "..", "latest"):
        ap.error("run name may only use letters, digits, '_', '-', '.' (and not 'latest')")

    name = args.name
    run_dir = args.runs_dir.resolve() / name
    if run_dir.exists():
        if not args.overwrite:
            ap.error("run '{}' already exists ({}); pick another name or pass --overwrite"
                     .format(name, run_dir))
        shutil.rmtree(str(run_dir))
    run_dir.mkdir(parents=True)
    started = datetime.datetime.now()
    print("Run directory:", run_dir, flush=True)

    results = {}
    for m in args.modes:
        out = run_dir / m
        r = dict(run=run_mode(m, out, args))
        if r["run"]["ok"]:
            r.update(area=parse_area(out), qor=parse_qor(out), hierarchy=parse_hier(out),
                     timing=parse_timing(out), power=parse_power(out),
                     violators=count_violators(out))
        results[m] = r

    version = next((r["run"]["version"] for r in results.values() if r["run"]["version"]), "unknown")
    info = dict(run=name, date=started.strftime("%Y-%m-%d %H:%M:%S"), top=TOP,
                rtl_root=str(args.rtl_root.resolve()),
                library=args.lib, clock_period_ns=args.clock_period,
                io_delay_frac=args.io_delay_frac, gate_clock=args.gate_clock,
                defines=" ".join(args.define) or "none",
                n_paths=args.n_paths,
                modes=" ".join(args.modes), keep_work=args.keep_work,
                runs_dir=str(args.runs_dir.resolve()), git=git_desc(), dc_version=version,
                command=" ".join([Path(sys.executable).name] + sys.argv))
    md = markdown(info, results)
    (run_dir / "summary.md").write_text(md + "\n")
    width = max(len(k) for k in info)
    (run_dir / "run_info.txt").write_text(
        "".join("{:<{}}  {}\n".format(k, width, v) for k, v in info.items()))
    (run_dir / "summary.json").write_text(json.dumps(dict(info=info, results=results), indent=2) + "\n")

    latest = run_dir.parent / "latest"
    try:
        if latest.is_symlink() or latest.exists():
            latest.unlink()
        latest.symlink_to(run_dir.name)
    except OSError:
        pass

    print()
    print(md)
    print("\nSummary:", run_dir / "summary.md")
    return 0 if all(r["run"]["ok"] for r in results.values()) else 1


if __name__ == "__main__":
    sys.exit(main())

"""Combine find_min_period.py sweeps and VCS benchmark summaries into one
PPA comparison of the design steps listed in STEPS below.

Usage (Python 3.6+):
    python3 scripts/compare_runs.py [--out docs/ppa_comparison.md]

Inputs per step (paths relative to the repo root):
  sweep / sweep_cg  build/dc_runs/<name>/ from find_min_period.py (without / with
                    --gate-clock). Timing, area and power come from these; power
                    is read from each sweep's 1.000 ns trial so every design is
                    compared at the same clock frequency.
  bench             a run_lrc_simulation.py summary.json, or the frozen
                    results/baseline_v1/benchmark.json, for benchmark cycles.
To add an experiment: run both sweeps and the VCS suite, then append a step.
"""
import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import run_dc  # noqa: E402

ROOT = run_dc.ROOT
COMMON_PERIOD = "1.000ns"   # every sweep starts here and every design meets it

STEPS = [
    dict(id="A", label="Original baseline", ref="14a7952 (baseline-v1 RTL)",
         change="Single one-beat W/R register per master (1 beat per 2 cycles); bursts of 1-2 beats.",
         sweep="sweep_baseline", sweep_cg="sweep_baseline_cg",
         bench="results/baseline_v1/benchmark.json"),
    dict(id="B", label="Skid buffer, 2-beat", ref="b99534c without the burst-length change",
         change="W/R registers replaced by a two-entry skid buffer with registered READY (1 beat/cycle).",
         sweep="sweep_skid2", sweep_cg=None, bench="build/sim_summaries/skid2.json"),
    dict(id="C", label="Skid buffer, 16-beat", ref="b99534c",
         change="Successful bursts extended to the AXI3 limit of 16 beats.",
         sweep="sweep_burst16", sweep_cg="sweep_burst16_cg", bench="build/sim_summaries/skid16.json"),
    dict(id="D", label="Pointer FIFO, data reset", ref="544d0db (its default: data reset on)",
         change="Skid buffer replaced by a two-entry pointer FIFO whose free slot loads every cycle.",
         sweep="sweep_fifo_reset", sweep_cg="sweep_fifo_reset_cg",
         bench="build/sim_summaries/fifo_reset.json"),
    dict(id="E", label="Pointer FIFO, no data reset", ref="544d0db with +define+AXI_NO_DATA_RESET",
         change="FIFO data registers no longer reset; only valid flags and pointers do.",
         sweep="sweep_fifo_noreset", sweep_cg="sweep_fifo_noreset_cg",
         bench="build/sim_summaries/fifo_noreset.json"),
    dict(id="F", label="FIFO + registered legality", ref="2f22eb6",
         change="Burst-legality check registered at address capture instead of recomputed from address_q.",
         sweep="sweep_legalq", sweep_cg="sweep_legalq_cg", bench="build/sim_summaries/fifo_legalq.json"),
]


# --------------------------------------------------------------------- loading
def load_sweep(name):
    if not name:
        return None
    d = ROOT / "build" / "dc_runs" / name
    r = json.loads((d / "min_period.json").read_text())
    best = Path(r["best_dir"])
    common = d / "trials" / COMMON_PERIOD
    area_best = run_dc.parse_area(best)
    return dict(name=name, period=r["min_period"], fails=r["failing_bound"],
                area_min=r["area_at_min"], area_common=run_dc.parse_area(common)["total_cell_area"],
                seq_cells=area_best["sequential_cells"], power=run_dc.parse_power(common),
                path=(r["trials"] and next((t for t in r["trials"] if t["dir"] == r["best_dir"]), {})),
                gate=r.get("gate_clock", False))


def load_bench(path):
    r = json.loads((ROOT / path).read_text())
    scen = r["scenarios"] if "scenarios" in r else r["benchmark"]["scenarios"]
    return {s["name"]: s for s in scen}


def derive(step, sw, bench):
    """Per-design performance figures from benchmark cycles and the min period."""
    T = sw["period"]
    one, two = bench["single_master_1beat"], bench["single_master_2beat"]
    beat_cycles = two["read_latency_cycles"] - one["read_latency_cycles"]
    longest = bench.get("single_master_16beat", two)
    burst = 16 if "single_master_16beat" in bench else 2
    p_common = sw["power"]["total"]   # mW at 1 ns
    return dict(T=T, mhz=1000.0 / T, beat_cycles=beat_cycles, beat_ns=beat_cycles * T,
                one_ns=one["cycles"] * T, two_ns=two["cycles"] * T, burst=burst,
                stream_ns_per_beat=longest["cycles"] / longest["transferred_beats"] * T,
                stream_bytes_per_ns=16.0 / (longest["cycles"] / longest["transferred_beats"] * T),
                energy_per_beat_pj=p_common * beat_cycles * 1.0)   # mW * cycles * 1 ns = pJ


# ------------------------------------------------------------------ formatting
def f(v, d=2):
    return "n/a" if v is None else "{:,.{}f}".format(v, d)


def pct(a, b):
    if a is None or b is None or a == 0:
        return "n/a"
    return "{:+.1f}%".format(100.0 * (b - a) / a)


def dlt(a, b, d=3, unit=""):
    if a is None or b is None:
        return "n/a"
    return "{:+,.{}f}{} ({})".format(b - a, d, unit, pct(a, b))


def table(head, rows, align=None):
    align = align or ["---"] + ["---:"] * (len(head) - 1)
    return ["| " + " | ".join(head) + " |", "|" + "|".join(align) + "|"] + \
           ["| " + " | ".join(str(c) for c in r) + " |" for r in rows] + [""]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--out", type=Path, default=ROOT / "build" / "dc_runs" / "ppa_comparison.md")
    args = ap.parse_args()

    data = []
    for s in STEPS:
        sw, cg = load_sweep(s["sweep"]), load_sweep(s["sweep_cg"])
        bench = load_bench(s["bench"])
        data.append(dict(step=s, sw=sw, cg=cg, bench=bench,
                         perf=derive(s, sw, bench), perf_cg=derive(s, cg, bench) if cg else None))
    base = data[0]
    best = data[-1]
    first = base["sw"]
    lib = Path(run_dc.DEFAULT_LIB).name

    L = ["# PPA comparison: lightweight AXI3 interconnect optimizations", ""]
    L += ["Synopsys DC T-2022.03 `compile_ultra -no_autoungroup`, library `{}`, typical corner; "
          "I/O delay 0.2 x period on all data ports; ideal clock, no wire-load model. "
          "Minimum period found by bisection between {} and 0.25 ns (resolution 0.05 ns) using DC's "
          "MET/VIOLATED label; every design is evaluated at the same trial periods. Power is DC's "
          "vectorless `report_power` (default switching activity) at a common 1 ns clock.".format(
              lib, COMMON_PERIOD.replace("ns", " ns")), ""]

    L += ["## Design steps", ""]
    L += table(["Step", "Design", "Change from previous step", "Source"],
               [(s["step"]["id"], s["step"]["label"], s["step"]["change"], s["step"]["ref"])
                for s in data], ["---", "---", "---", "---"])

    def summary(key):
        rows = []
        for d in data:
            sw = d[key]
            if not sw:
                rows.append((d["step"]["id"], d["step"]["label"]) + ("not run",) + ("",) * 6)
                continue
            p = sw["power"]
            rows.append((d["step"]["id"], d["step"]["label"],
                         "**{:.3f}**".format(sw["period"]), "{:.3f}".format(sw["fails"]),
                         "{:,.0f}".format(1000 / sw["period"]), f(sw["area_min"], 0),
                         f(sw["area_common"], 0), int(sw["seq_cells"]), f(p["total"], 2)))
        return table(["Step", "Design", "Min period (ns)", "Fails at (ns)", "Fmax (MHz)",
                      "Area at min period", "Area at 1 ns", "Sequential cells", "Power at 1 ns (mW)"],
                     rows, ["---", "---"] + ["---:"] * 7)

    L += ["## Results without clock gating", ""] + summary("sw")
    L += ["## Results with clock gating", ""] + summary("cg")

    def steps(key):
        rows, prev = [], None
        for d in data:
            sw = d[key]
            if sw and prev:
                rows.append(("{} -> {}".format(prev["step"]["id"], d["step"]["id"]),
                             dlt(prev[key]["period"], sw["period"], 3, " ns"),
                             dlt(prev[key]["area_min"], sw["area_min"], 0),
                             dlt(prev[key]["area_common"], sw["area_common"], 0),
                             dlt(prev[key]["power"]["total"], sw["power"]["total"], 2, " mW")))
            if sw:
                prev = d
        return table(["Step", "Min period", "Area at min period", "Area at 1 ns", "Power at 1 ns"],
                     rows, ["---"] + ["---:"] * 4)

    L += ["## Change at each step (vs. previous step, same gating)", ""]
    L += ["### Without clock gating", ""] + steps("sw")
    L += ["### With clock gating (step B was not gated; C is compared with A)", ""] + steps("cg")

    def vs_orig(key, ref):
        rows = []
        for d in data[1:]:
            sw = d[key]
            if not sw:
                continue
            rows.append((d["step"]["id"], d["step"]["label"],
                         dlt(ref["period"], sw["period"], 3, " ns"),
                         dlt(ref["area_min"], sw["area_min"], 0),
                         dlt(ref["area_common"], sw["area_common"], 0),
                         dlt(ref["power"]["total"], sw["power"]["total"], 2, " mW")))
        return table(["Step", "Design", "Min period", "Area at min period", "Area at 1 ns",
                      "Power at 1 ns"], rows, ["---", "---"] + ["---:"] * 4)

    L += ["## Cumulative change vs. the original", ""]
    L += ["### Ungated vs. ungated original (A)", ""] + vs_orig("sw", base["sw"])
    L += ["### Gated vs. gated original (A + gating)", ""] + vs_orig("cg", base["cg"])

    def perf(key, pkey):
        rows = []
        for d in data:
            p = d[pkey]
            if not p:
                continue
            rows.append((d["step"]["id"], d["step"]["label"], "{:.3f}".format(p["T"]),
                         "{:g}".format(p["beat_cycles"]), f(p["beat_ns"], 3),
                         p["burst"], f(p["stream_ns_per_beat"], 3), f(p["stream_bytes_per_ns"], 1),
                         f(p["one_ns"], 1), f(p["two_ns"], 1), f(p["energy_per_beat_pj"], 1)))
        return table(["Step", "Design", "Clock (ns)", "Cycles per burst beat", "ns per burst beat",
                      "Longest burst", "Streaming ns/beat", "Streaming B/ns",
                      "1-beat benchmark (ns)", "2-beat benchmark (ns)", "Energy per burst beat (pJ)"],
                     rows, ["---", "---"] + ["---:"] * 9)

    L += ["## Workload performance at each design's minimum period", ""]
    L += ["Benchmark cycles from the VCS deterministic benchmark (16 write/read pairs, one master, "
          "no stalls) multiplied by the design's minimum period. Streaming uses the longest burst the "
          "design supports. Energy per burst beat = power at 1 ns x cycles per beat x 1 ns.", ""]
    L += ["### Without clock gating", ""] + perf("sw", "perf")
    L += ["### With clock gating", ""] + perf("cg", "perf_cg")

    b, o, og = best["perf_cg"], base["perf"], base["perf_cg"]
    L += ["## Current design ({} + gating) vs. original".format(best["step"]["id"]), ""]
    L += table(["Metric", "Original", "Original + gating", "{} + gating".format(best["step"]["id"]),
                "vs. original", "vs. original + gating"], [
        ("Min period (ns)", f(o["T"], 3), f(og["T"], 3), f(b["T"], 3), pct(o["T"], b["T"]), pct(og["T"], b["T"])),
        ("Area at min period", f(first["area_min"], 0), f(base["cg"]["area_min"], 0), f(best["cg"]["area_min"], 0),
         pct(first["area_min"], best["cg"]["area_min"]), pct(base["cg"]["area_min"], best["cg"]["area_min"])),
        ("Power at 1 ns (mW)", f(first["power"]["total"]), f(base["cg"]["power"]["total"]),
         f(best["cg"]["power"]["total"]), pct(first["power"]["total"], best["cg"]["power"]["total"]),
         pct(base["cg"]["power"]["total"], best["cg"]["power"]["total"])),
        ("ns per burst beat", f(o["beat_ns"], 3), f(og["beat_ns"], 3), f(b["beat_ns"], 3),
         pct(o["beat_ns"], b["beat_ns"]), pct(og["beat_ns"], b["beat_ns"])),
        ("Streaming B/ns (longest burst)", f(o["stream_bytes_per_ns"], 1), f(og["stream_bytes_per_ns"], 1),
         f(b["stream_bytes_per_ns"], 1), pct(o["stream_bytes_per_ns"], b["stream_bytes_per_ns"]),
         pct(og["stream_bytes_per_ns"], b["stream_bytes_per_ns"])),
        ("1-beat benchmark (ns)", f(o["one_ns"], 1), f(og["one_ns"], 1), f(b["one_ns"], 1),
         pct(o["one_ns"], b["one_ns"]), pct(og["one_ns"], b["one_ns"])),
        ("2-beat benchmark (ns)", f(o["two_ns"], 1), f(og["two_ns"], 1), f(b["two_ns"], 1),
         pct(o["two_ns"], b["two_ns"]), pct(og["two_ns"], b["two_ns"])),
        ("Energy per burst beat (pJ)", f(o["energy_per_beat_pj"], 1), f(og["energy_per_beat_pj"], 1),
         f(b["energy_per_beat_pj"], 1), pct(o["energy_per_beat_pj"], b["energy_per_beat_pj"]),
         pct(og["energy_per_beat_pj"], b["energy_per_beat_pj"])),
    ], ["---"] + ["---:"] * 5)

    def paths(key):
        rows = []
        for d in data:
            sw = d[key]
            if sw and sw["path"]:
                rows.append((d["step"]["id"], f(sw["period"], 3),
                             "`{}`".format(sw["path"].get("startpoint")),
                             "`{}`".format(sw["path"].get("endpoint"))))
        return table(["Step", "Min period (ns)", "Startpoint", "Endpoint"], rows,
                     ["---", "---:", "---", "---"])

    L += ["## Critical path at each minimum period", ""]
    L += ["### Without clock gating", ""] + paths("sw")
    L += ["### With clock gating", ""] + paths("cg")

    L += ["## Limitations", ""]
    L += ["- True minimum periods lie between the *Fails at* and *Min period* values; differences "
          "smaller than one bisection step (about 0.05 ns) are not resolved.",
          "- Ideal clock and no wire load make absolute Fmax optimistic; compare designs relatively.",
          "- Power uses default switching activity, so it scales mainly with flip-flop count and does not "
          "reflect real traffic; the gated data-reset FIFO (D) is penalized because reset is modeled as "
          "toggling. Clock-tree power is not included.",
          "- Clock-gated netlists are inserted by DC and have not been simulated or formally checked. "
          "Their sequential-cell counts include DC's clock-gating latches (one per gated register group).",
          "- All RTL steps pass the full VCS suite (controls, isolation, 5 seeds, 7 fault checks, benchmark).",
          ""]

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text("\n".join(L))
    print("Wrote", args.out)


if __name__ == "__main__":
    main()

"""Archive text evidence and compare completed LRC experiments (Python 3.6+)."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
import shutil


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ppa", required=True)
    parser.add_argument("--regressions", required=True,
                        help="JSON object mapping variant names to regression directories")
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    source = Path(args.ppa).resolve()
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=False)
    regressions = json.loads(Path(args.regressions).read_text())
    rows = []

    def copy(src, dest):
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(str(src), str(dest))

    for variant in ["baseline", "A", "B", "C", "AB", "feature4"]:
        src = source / variant
        dest = output / "ppa" / variant
        manifest = json.loads((src / "manifest.json").read_text())
        assert all(s["status"] == "PASS" for s in manifest["stages"]), variant
        copy(src / "manifest.json", dest / "manifest.json")
        for stage in ["synth", "apr"]:
            for name in ["console.log", "area.rpt", "timing.rpt", "hold.rpt", "constraints.rpt",
                         "check_design.rpt", "check_timing.rpt", "resources.rpt", "mapped.sdc",
                         "drc.rpt", "connectivity.rpt"]:
                if (src / stage / name).is_file():
                    copy(src / stage / name, dest / stage / name)
        summaries = {}
        for mode in ["setup", "hold"]:
            for f in sorted((src / "apr" / ("timing_" + mode)).glob("*.gz")):
                text = gzip.open(str(f), "rt").read()
                target = dest / "apr" / ("timing_" + mode) / f.stem
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(text)
                if f.name.endswith("summary.gz"):
                    summaries[mode] = text
        setup, hold = [float(re.search(r"WNS \(ns\):\|\s*([-.0-9]+)", summaries[m]).group(1))
                       for m in ["setup", "hold"]]
        cap, tran = [int(re.search(r"\|\s*" + metric + r"\s*\|\s*(\d+)", summaries["setup"]).group(1))
                     for metric in ["max_cap", "max_tran"]]
        geometry_ok = "No DRC violations were found" in (src / "apr/drc.rpt").read_text()
        connectivity_ok = "Found no problems or warnings." in (src / "apr/connectivity.rpt").read_text()
        netlist = (src / "apr/routed.v").read_text()
        excluded = manifest["configuration"]["excluded_cells"]
        unused_ok = not any(re.search(r"(?m)^\s*" + c + r"\s", netlist) for c in excluded)
        synth_area = float(re.search(r"Total cell area:\s*([.0-9]+)",
                                    (src / "synth/area.rpt").read_text()).group(1))
        area_match = re.search(r"(?m)^axi_interconnect_top\s+(\d+)\s+([.0-9]+)",
                               (src / "apr/area.rpt").read_text())
        quality_ok = setup >= 0 and hold >= 0 and cap == 0 and tran == 0 and geometry_ok and connectivity_ok and unused_ok
        rows.append(dict(variant=variant, synth_cell_area_um2=synth_area,
                         routed_instances=int(area_match.group(1)), routed_cell_area_um2=float(area_match.group(2)),
                         setup_wns_ns=setup, hold_wns_ns=hold, clock_ns=manifest["clock_ns"],
                         max_cap_nets=cap, max_transition_nets=tran,
                         geometry_drc_zero=geometry_ok, connectivity_clean=connectivity_ok,
                         excluded_cells_absent=unused_ok, physical_checks="PASS" if quality_ok else "FAIL",
                         netlist_sha256=digest(src / "apr/routed.v"),
                         sdf_sha256=digest(src / "apr/routed.sdf")))
    for variant, directory in regressions.items():
        src = Path(directory).resolve()
        summary = json.loads((src / "summary.json").read_text())
        assert summary["status"] == "PASS", variant
        for f in src.rglob("*"):
            # Text evidence only; omit generated code, executables and databases.
            if f.is_file() and (f.parent == src and f.suffix in [".log", ".json", ".patch"] or
                               "_coverage" in str(f.parent) and f.suffix == ".txt"):
                copy(f, output / "regression" / variant / f.relative_to(src))
    baseline = rows[0]["routed_cell_area_um2"]
    for row in rows:
        row["area_change_percent"] = 100 * (row["routed_cell_area_um2"] / baseline - 1)
    (output / "comparison.json").write_text(json.dumps(rows, indent=2) + "\n")
    (output / "SHA256SUMS.json").write_text(json.dumps(
        {str(f.relative_to(output)): digest(f) for f in sorted(output.rglob("*")) if f.is_file()}, indent=2) + "\n")
    print(json.dumps(rows, indent=2))


if __name__ == "__main__":
    main()

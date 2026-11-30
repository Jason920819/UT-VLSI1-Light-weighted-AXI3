"""Run the frozen AXI3 functional tests using LRC VCS (Python 3.6+).

No RTL/testbench files are rewritten. Assertions remain enabled. Build products
and coverage databases stay under build/; portable evidence can be archived.
"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shlex
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
METRICS = "line+cond+tgl+fsm+branch+assert"
SEEDS = [1, 7, 42, 2026, 920819]
FAULTS = ["WID", "WLAST", "BID", "RID", "RLAST", "BRESP", "RRESP"]


def sha256(path):
    return hashlib.sha256(path.read_bytes().replace(b"\r\n", b"\n")).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", default="build/lrc_simulation")
    parser.add_argument("--coverage", action="store_true",
                        help="Collect DUT code/assertion coverage and run URG")
    parser.add_argument("--archive", help="Copy text logs, summary and URG text reports here")
    parser.add_argument("--define", action="append", default=[], metavar="MACRO",
                        help="Extra +define+ for every VCS compile (repeatable), "
                             "e.g. AXI_NO_DATA_RESET")
    parser.add_argument("--allow-modified-rtl", action="store_true",
                        help="Run on RTL that differs from the frozen baseline (optimization "
                             "experiments). Hash differences are recorded, not fatal, and the "
                             "benchmark is compared with the baseline instead of required to match.")
    args = parser.parse_args()
    os.chdir(str(ROOT))
    out = (ROOT / args.output).resolve()
    out.mkdir(parents=True, exist_ok=False)
    report = dict(schema_version=1, started_utc=datetime.datetime.utcnow().isoformat()+"Z",
                  host=platform.node(), platform=platform.platform(),
                  python=sys.version, seeds=SEEDS, coverage_requested=args.coverage,
                  tests=[], commands=[], status="RUNNING")

    def save():
        (out / "summary.json").write_text(json.dumps(report, indent=2)+"\n")

    def run(command, name, timeout=120):
        command = [str(c) for c in command]
        start = time.monotonic()
        timed_out = False
        try:
            result = subprocess.run(command, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, universal_newlines=True,
                                    timeout=timeout)
            output, rc = result.stdout, result.returncode
        except subprocess.TimeoutExpired as exc:
            output = exc.stdout or b""
            if isinstance(output, bytes):
                output = output.decode("utf-8", errors="replace")
            rc, timed_out = None, True
        except OSError as exc:
            output, rc = str(exc), None
        record = dict(command=command, log=name+".log", returncode=rc,
                      timed_out=timed_out, elapsed_seconds=time.monotonic()-start)
        header = "# cwd: {}\n# command: {}\n# returncode: {}\n# timed_out: {}\n".format(
            ROOT, " ".join(shlex.quote(c) for c in command), rc, timed_out)
        (out / record["log"]).write_text(header+output)
        report["commands"].append(record)
        save()
        return output, record

    def test(name, ok, **fields):
        record = dict(name=name, status="PASS" if ok else "FAIL", **fields)
        report["tests"].append(record)
        print("{} {}".format(record["status"], name), flush=True)
        save()

    def clean(output, rec):
        # VCS can return zero for a $error or assertion termination. Inspect
        # diagnostics as well as the exit code and the test's completion marker.
        return (rec["returncode"] == 0 and not rec["timed_out"] and
                not re.search(r"(?m)^(?:Error(?:-|:)|Fatal(?:-|:))", output) and
                not re.search(r"\bfailed at\b|AXI_PROTOCOL_|Watchdog|watchdog|FAULT_NOT_DETECTED", output))

    provenance = json.loads((ROOT / "results/lrc_simulation/source_provenance.json").read_text())
    report["source"] = {k: provenance[k] for k in (
        "repository", "source_branch", "source_commit", "baseline_tag", "tag_object", "tag_commit")}
    baseline = json.loads((ROOT / "results/baseline_v1/benchmark.json").read_text())
    manifest = json.loads((ROOT / "results/baseline_v1/manifest.json").read_text())
    hashes = {p: sha256(ROOT / p) for p in baseline["source_sha256"]}
    report["source_sha256"] = hashes
    report["runner_sha256"] = sha256(Path(__file__))
    mismatches = [p for p, h in baseline["source_sha256"].items() if hashes[p] != h]
    mismatches += [p for p, h in manifest["rtl_sha256"].items() if sha256(ROOT/p) != h]
    tag_blobs = {f["path"]: f["git_blob_sha1"] for f in provenance["tag_files"]}
    report["tag_input_mismatches"] = [p for p in hashes if hashlib.sha1(
        b"blob "+str(len((ROOT/p).read_bytes())).encode()+b"\0"+(ROOT/p).read_bytes()
    ).hexdigest() != tag_blobs[p]]
    report["modified_rtl_allowed"] = args.allow_modified_rtl
    report["defines"] = args.define
    if args.allow_modified_rtl:
        print("NOTE modified RTL allowed; differs from baseline: {}".format(
            ", ".join(sorted(set(mismatches) | set(report["tag_input_mismatches"]))) or "none"),
            flush=True)
    else:
        test("baseline_input_hashes", not mismatches and not report["tag_input_mismatches"],
             mismatches=sorted(set(mismatches)))
    if (mismatches or report["tag_input_mismatches"]) and not args.allow_modified_rtl:
        report["status"] = "FAIL"
        save()
        return 1
    version, rec = run([os.environ.get("VCS", "vcs"), "-ID"], "tool_version")
    report["tool_version"] = version
    run(["gcc", "--version"], "compiler_version")
    # Record module configuration paths, without copying license key contents.
    report["environment"] = {k: os.environ.get(k) for k in (
        "VCS_HOME", "VCS_TARGET_ARCH", "LM_LICENSE_FILE", "SNPSLMD_LICENSE_FILE")}
    save()
    for top in ("tb_axi_controls", "tb_axi_isolation", "tb_axi_interconnect"):
        exe = out / top
        db = out / (top+".vdb")
        command = [os.environ.get("VCS", "vcs"), "-full64", "-sverilog",
                   "-assert", "svaext+enable_hier", "-timescale=1ns/1ps",
                   "-f", "rtl/files.f", "tb/axi_if_record_harness.sv",
                   "tb/"+top+".sv", "-top", top, "-o", exe,
                   "-Mdir="+str(out/(top+"_csrc"))] + ["+define+"+d for d in args.define]
        if args.coverage:
            hier = out / (top+"_coverage.hier")
            paths = [top+".arb", top+".tracker"] if top == "tb_axi_controls" else [top+".dut"]
            hier.write_text("".join("+tree "+p+" 0\n" for p in paths))
            command += ["-cm", METRICS, "-cm_dir", db, "-cm_hier", hier]
        output, rec = run(command, top+"_compile", timeout=600)
        ok = rec["returncode"] == 0 and exe.is_file() and not re.search(
            r"(?m)^Error|Failed to obtain license", output)
        test(top+"_compile", ok, log=rec["log"])
        if not ok:
            report["tests"].append(dict(name=top+"_simulation", status="NOT_RUN",
                                         reason="Compilation or license failed"))
            continue

        def simulate(name, seed=1, extra=(), cov=True):
            cmd = [exe, "+SEED="+str(seed), "+ntb_random_seed="+str(seed),
                   "-assert", "finish_maxfail=1"]+list(extra)
            if args.coverage:
                # Exclude deliberate violations from the positive-test coverage
                # report. A separate DB retains their assertion evidence.
                cmd += ["-cm", METRICS, "-cm_dir", db if cov else out/(top+"_faults.vdb"),
                        "-cm_name", name]
            return run(cmd, name)

        for seed in SEEDS if top == "tb_axi_interconnect" else [1]:
            name = top+"_seed_"+str(seed)
            output, rec = simulate(name, seed)
            marker = {"tb_axi_controls": "PASS controls:",
                      "tb_axi_isolation": "PASS isolation:",
                      "tb_axi_interconnect": "PASS seed="}[top]
            ok = clean(output, rec) and marker in output
            fields = dict(seed=seed, log=rec["log"])
            if top == "tb_axi_interconnect":
                patterns = {
                    "traffic": r"TRAFFIC PASS addresses=(\d+) writes=(\d+) reads=(\d+)",
                    "error_phase": r"ERROR PASS addresses=(\d+) writes=(\d+) reads=(\d+)",
                    "stalls": r"STALL COVERAGE AW=(\d+) W=(\d+) B=(\d+) AR=(\d+) R=(\d+)",
                    "completion": r"PASS seed=(\d+) cycles=(\d+)"}
                for key, pattern in patterns.items():
                    match = re.search(pattern, output)
                    fields[key] = list(map(int, match.groups())) if match else None
                    ok = ok and match is not None
                ok = (ok and fields["traffic"] == [414, 206, 208] and
                      fields["error_phase"] == [605, 302, 303] and
                      all(n > 0 for n in fields["stalls"]) and
                      fields["completion"][0] == seed and "FAIR PASS:" in output)
            test(name, ok, **fields)
        if top == "tb_axi_interconnect":
            for fault, marker in enumerate(FAULTS, 1):
                name = "fault_"+str(fault)+"_"+marker
                output, rec = simulate(name, extra=["+FAULT="+str(fault)], cov=False)
                markers = re.findall(r"AXI_PROTOCOL_([A-Z]+):", output)
                # Check both the named assertion's action and VCS's assertion
                # failure/termination record; crashes and watchdogs never pass.
                ok = (not rec["timed_out"] and rec["returncode"] in (0, 1) and
                      set(markers) == {marker} and "failed at" in output and
                      "maximum allowed limit (1)" in output and
                      not re.search(r"Watchdog|watchdog|FAULT_NOT_DETECTED|Fatal|Error-\[", output))
                test(name, ok, seed=1, expected_assertion="AXI_PROTOCOL_"+marker,
                     observed_assertions=markers, log=rec["log"],
                     simulator_returncode=rec["returncode"])
            output, rec = simulate("benchmark", extra=["+BENCH"])
            scenarios = []
            for line in output.splitlines():
                if not line.startswith("BENCH,"):
                    continue
                _, name, tx, cycles, reads, writes, rsum, wsum, beats = line.split(",")
                tx, cycles, reads, writes, rsum, wsum, beats = map(
                    int, (tx, cycles, reads, writes, rsum, wsum, beats))
                scenarios.append(dict(name=name, transactions=tx, cycles=cycles,
                    reads=reads, writes=writes, read_latency_cycles=rsum/reads,
                    write_latency_cycles=wsum/writes, transferred_beats=beats,
                    bytes_per_cycle=beats*16/cycles))
            report["benchmark"] = dict(scenarios=scenarios,
                simulation_clock_period_ns=10,
                latency_definition=baseline["latency_definition"],
                matches_frozen_reference=scenarios == baseline["scenarios"],
                hardware_fmax=None, area=None, power=None)
            if args.allow_modified_rtl:
                base = {s["name"]: s for s in baseline["scenarios"]}
                report["benchmark"]["vs_baseline"] = [dict(
                    name=s["name"], baseline_cycles=base[s["name"]]["cycles"], cycles=s["cycles"],
                    baseline_read_latency=base[s["name"]]["read_latency_cycles"],
                    read_latency=s["read_latency_cycles"],
                    baseline_write_latency=base[s["name"]]["write_latency_cycles"],
                    write_latency=s["write_latency_cycles"]) for s in scenarios if s["name"] in base]
                for row in report["benchmark"]["vs_baseline"]:
                    print("BENCH {name}: cycles {baseline_cycles} -> {cycles}, read latency "
                          "{baseline_read_latency} -> {read_latency}, write latency "
                          "{baseline_write_latency} -> {write_latency}".format(**row), flush=True)
                # Scenarios shared with the baseline must do the same work; extra
                # scenarios (e.g. 16-beat bursts) are reported but have no reference.
                same_work = all(base[s["name"]]["transactions"] == s["transactions"] and
                                base[s["name"]]["transferred_beats"] == s["transferred_beats"]
                                for s in scenarios if s["name"] in base) and \
                    set(base) <= {s["name"] for s in scenarios}
                for s in scenarios:
                    if s["name"] not in base:
                        print("BENCH {name}: cycles {cycles}, read latency {read_latency_cycles}, "
                              "write latency {write_latency_cycles} (no baseline)".format(**s),
                              flush=True)
                test("benchmark", clean(output, rec) and "PASS deterministic benchmark" in output
                     and same_work, log=rec["log"])
            else:
                test("benchmark", clean(output, rec) and "PASS deterministic benchmark" in output
                     and scenarios == baseline["scenarios"], log=rec["log"])
        if args.coverage:
            output, rec = run([os.environ.get("URG", "urg"), "-dir", db,
                               "-format", "both", "-report", out/(top+"_coverage")],
                              top+"_urg", timeout=600)
            test(top+"_coverage_report", rec["returncode"] == 0 and
                 (out/(top+"_coverage")/"dashboard.txt").is_file(), log=rec["log"])
    report["status"] = "PASS" if all(t["status"] == "PASS" for t in report["tests"]) else "FAIL"
    report["finished_utc"] = datetime.datetime.utcnow().isoformat()+"Z"
    save()
    if args.archive:
        archive = (ROOT / args.archive).resolve()
        archive.mkdir(parents=True, exist_ok=False)
        for path in list(out.glob("*.log"))+[out/"summary.json"]:
            shutil.copy2(str(path), str(archive/path.name))
        for folder in out.glob("*_coverage"):
            target = archive / folder.name
            target.mkdir()
            for path in folder.glob("*.txt"):
                shutil.copy2(str(path), str(target/path.name))
        inventory = {str(p.relative_to(archive)): hashlib.sha256(p.read_bytes()).hexdigest()
                     for p in sorted(archive.rglob("*")) if p.is_file()}
        (archive/"SHA256SUMS.json").write_text(json.dumps(inventory, indent=2)+"\n")
    print("Overall: "+report["status"]+"; evidence: "+str(out), flush=True)
    return 0 if report["status"] == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())

"""Run real Verilator lint/build/simulation, failing on any tool/test error.

Requires Python 3.9+, Verilator 5.x, GNU make and a C++20 compiler on PATH.
VERILATOR may name a portable verilator_bin.exe; default is verilator.
"""
import os
import json
import hashlib
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
BUILD = ROOT / "build"
BUILD.mkdir(exist_ok=True)
VERILATOR = os.environ.get("VERILATOR", "verilator")


def run(args, log):
    result = subprocess.run([str(a) for a in args], text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
    (BUILD / log).write_text(result.stdout, encoding="utf-8")
    print(result.stdout)
    if result.returncode:
        raise SystemExit(result.returncode)
    return result.stdout


# Unused package constants and unused channels are expected for split paths.
# Do not suppress width, latch, combinational-loop or multiple-driver warnings.
common = ["-Wall", "-Wno-UNUSEDSIGNAL", "-Wno-UNUSEDPARAM", "-Wno-PINCONNECTEMPTY"]
version = run([VERILATOR, "--version"], "tool_version.log").strip()
run([VERILATOR, "--lint-only", *common, "--top-module", "axi_interconnect_top",
     "-f", "rtl/files.f"], "lint.log")
run([VERILATOR, "--lint-only", *common, "--top-module", "axi_if_record_harness",
     "-f", "rtl/files.f", "tb/axi_if_record_harness.sv"], "interface_lint.log")
for top in ("tb_axi_controls", "tb_axi_isolation", "tb_axi_interconnect"):
    out = BUILD / top
    run([VERILATOR, "--binary", "--assert", "--timing", "-j", "2", *common,
         "-Wno-TIMESCALEMOD", "-Wno-BLKSEQ",
         # Verilator 5.020 can split a large timed initial block between a
         # fork's setup and its join, emitting a coroutine with no co_await
         # that segfaults at runtime. Keep generated functions unsplit.
         "--output-split-cfuncs", "0",
         "--top-module", top, "--Mdir", out, "-f", "rtl/files.f",
         "tb/axi_if_record_harness.sv", f"tb/{top}.sv"],
        f"{top}_build.log")
    exe = out / (f"V{top}.exe" if os.name == "nt" else f"V{top}")
    for seed in ([1] if top != "tb_axi_interconnect" else [1, 7, 42, 2026, 920819]):
        # Older Verilator releases ignore the seed argument to $urandom().
        # Seed the simulator runtime too, so all supported versions vary traffic.
        output = run([exe, f"+SEED={seed}", f"+verilator+seed+{seed}"],
                     f"{top}_{seed}.log")
        if "PASS" not in output:
            raise SystemExit("Simulation exited without a PASS marker")
    if top == "tb_axi_interconnect":
        for fault, marker in enumerate(["WID", "WLAST", "BID", "RID", "RLAST", "BRESP", "RRESP"], 1):
            # Malformed endpoints must trigger a specific assertion, not just
            # any crash or watchdog. These failures are expected test results.
            result = subprocess.run([str(exe), f"+FAULT={fault}", "+verilator+seed+1"],
                                    text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
            (BUILD / f"fault_{fault}.log").write_text(result.stdout, encoding="utf-8")
            if result.returncode == 0 or f"AXI_PROTOCOL_{marker}:" not in result.stdout:
                print(result.stdout)
                raise SystemExit(f"Expected {marker} assertion was not detected")
            print(f"PASS expected-failure protocol monitor: {marker}")
        output = run([exe, "+BENCH", "+SEED=1", "+verilator+seed+1"], "benchmark.log")
        scenarios = []
        for line in output.splitlines():
            if not line.startswith("BENCH,"):
                continue
            _, name, tx, cycles, reads, writes, rsum, wsum, beats = line.split(",")
            cycles, reads, writes = int(cycles), int(reads), int(writes)
            scenarios.append(dict(name=name, transactions=int(tx), cycles=cycles,
                reads=reads, writes=writes, read_latency_cycles=float(rsum)/reads,
                write_latency_cycles=float(wsum)/writes, transferred_beats=int(beats),
                bytes_per_cycle=int(beats)*16/cycles))
        # The four frozen-baseline scenarios must be present; later experiments
        # may add more (e.g. 16-beat bursts), which are recorded as well.
        required = {"single_master_1beat", "single_master_2beat",
                    "parallel_slaves_2beat", "contended_slave_2beat"}
        missing = required - {s["name"] for s in scenarios}
        if missing:
            raise SystemExit("Missing deterministic benchmark scenarios: "
                             + ", ".join(sorted(missing)))
        # Hash only design/workload inputs, so documentation does not invalidate
        # measured data. Actual PPA needs a fixed technology library and flow.
        files = Path("rtl/files.f").read_text().splitlines() + [
            "rtl/files.f", "tb/tb_axi_interconnect.sv", "tb/axi_if_record_harness.sv",
            "scripts/run_regression.py"]
        hashes = {p: hashlib.sha256(Path(p).read_bytes().replace(b"\r\n", b"\n")).hexdigest()
                  for p in files if p.strip()}
        report = dict(schema_version=1, simulator=version, simulation_clock_period_ns=10,
            latency_definition="upstream address handshake to upstream final response handshake",
            workload="16 write/read pairs per master; no deliberate endpoint stalls or driver gaps",
            source_sha256=hashes, scenarios=scenarios,
            ppa=dict(technology_library=None, area=None, fmax=None, power=None,
                     status="not measured; simulation clock is not achieved hardware Fmax"))
        (BUILD / "benchmark.json").write_text(json.dumps(report, indent=2)+"\n", encoding="utf-8")
print("All lint, build and simulation checks passed.")

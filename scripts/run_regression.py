"""Run real Verilator lint/build/simulation, failing on any tool/test error.

Requires Python 3.9+, Verilator 5.x, GNU make and a C++20 compiler on PATH.
VERILATOR may name a portable verilator_bin.exe; default is verilator.
"""
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
BUILD = ROOT / "build"
BUILD.mkdir(exist_ok=True)
VERILATOR = os.environ.get("VERILATOR", "verilator")


def run(args, log):
    result = subprocess.run([str(a) for a in args], text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    (BUILD / log).write_text(result.stdout, encoding="utf-8")
    print(result.stdout)
    if result.returncode:
        raise SystemExit(result.returncode)
    return result.stdout


# Unused package constants and unused channels are expected for split paths.
# Do not suppress width, latch, combinational-loop or multiple-driver warnings.
common = ["-Wall", "-Wno-UNUSEDSIGNAL", "-Wno-UNUSEDPARAM", "-Wno-PINCONNECTEMPTY"]
run([VERILATOR, "--lint-only", *common, "--top-module", "axi_interconnect_top",
     "-f", "rtl/files.f"], "lint.log")
for top in ("tb_axi_controls", "tb_axi_interconnect"):
    out = BUILD / top
    run([VERILATOR, "--binary", "--assert", "--timing", "-j", "2", *common,
         "-Wno-TIMESCALEMOD", "-Wno-BLKSEQ",
         "--top-module", top, "--Mdir", out, "-f", "rtl/files.f", f"tb/{top}.sv"],
        f"{top}_build.log")
    exe = out / (f"V{top}.exe" if os.name == "nt" else f"V{top}")
    for seed in ([1] if top == "tb_axi_controls" else [1, 7, 42, 2026, 920819]):
        # Older Verilator releases ignore the seed argument to $urandom().
        # Seed the simulator runtime too, so all supported versions vary traffic.
        output = run([exe, f"+SEED={seed}", f"+verilator+seed+{seed}"],
                     f"{top}_{seed}.log")
        if "PASS" not in output:
            raise SystemExit("Simulation exited without a PASS marker")
print("All lint, build and simulation checks passed.")

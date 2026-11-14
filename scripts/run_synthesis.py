"""Generic synthesis smoke check. Requires Yosys with the slang frontend.

This is not technology-mapped area, timing or power signoff. Use the same
tool version and script for a meaningful generic-cell comparison.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess
from check_registered_boundary import check

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
BUILD = Path("build")
BUILD.mkdir(exist_ok=True)
YOSYS = os.environ.get("YOSYS", "yosys")
script = """read_slang --top axi_interconnect_top -DSYNTHESIS -f rtl/files.f
synth -top axi_interconnect_top -flatten
check -assert
scc -expect 0
select -assert-none t:$dlatch t:$_DLATCH_*
tee -o build/generic_stat.json stat -json
write_json build/generic_netlist.json
"""
(BUILD / "generic_synth.ys").write_text(script, encoding="utf-8")
result = subprocess.run([YOSYS, "-m", "slang", "-s", str(BUILD / "generic_synth.ys")],
                        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
(BUILD / "generic_synth.log").write_text(result.stdout, encoding="utf-8")
if result.returncode:
    print(result.stdout)
    raise SystemExit(result.returncode)
version = subprocess.check_output([YOSYS, "-V"], text=True).strip()
stats = json.loads((BUILD / "generic_stat.json").read_text())
paths = Path("rtl/files.f").read_text().splitlines()
hashes = {p: hashlib.sha256(Path(p).read_bytes().replace(b"\r\n", b"\n")).hexdigest()
          for p in paths if p.strip()}
boundary = check(BUILD / "generic_netlist.json")
report = dict(tool=version, top="axi_interconnect_top", flow=script, registered_boundary=boundary,
              source_sha256=hashes, statistics=stats,
              checks="no structural errors, combinational SCCs or inferred latch cells",
              limitation="generic cells only; no standard-cell library, STA or power analysis")
(BUILD / "synthesis.json").write_text(json.dumps(report, indent=2)+"\n", encoding="utf-8")
print(version)
print("PASS generic synthesis, structural check, zero combinational loops and no latches")
print(json.dumps(stats.get("design", stats.get("modules", {})), indent=2))

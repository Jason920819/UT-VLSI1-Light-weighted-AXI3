"""Compare a candidate against the frozen baseline under the same workload/tool.

Run the full candidate regression before invoking this command. PPA comparisons
must additionally fix library, constraints and physical implementation settings.
"""
import argparse
import json
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--reference", type=Path, default=Path("results/baseline_v1/benchmark.json"))
parser.add_argument("--candidate", type=Path, default=Path("build/benchmark.json"))
parser.add_argument("--output", type=Path, default=Path("build/comparison.json"))
args = parser.parse_args()
base, candidate = [json.loads(p.read_text(encoding="utf-8")) for p in (args.reference,args.candidate)]
for key in ("schema_version", "simulator", "latency_definition", "workload"):
    if base[key] != candidate[key]:
        raise SystemExit(f"Comparison rejected: {key} changed. Rerun both versions with one tool/workload.")
for path in ("tb/tb_axi_interconnect.sv", "tb/axi_if_record_harness.sv", "scripts/run_regression.py"):
    if base["source_sha256"][path] != candidate["source_sha256"][path]:
        raise SystemExit(f"Comparison rejected: {path} changed. Run identical benchmark sources on both designs.")
scenarios = {row["name"]: row for row in candidate["scenarios"]}
if set(scenarios) != {row["name"] for row in base["scenarios"]}:
    raise SystemExit("Comparison rejected: scenario set changed")
rows = []
for ref in base["scenarios"]:
    row = scenarios[ref["name"]]
    for key in ("transactions", "reads", "writes", "transferred_beats"):
        if row[key] != ref[key]:
            raise SystemExit(f"Comparison rejected: transaction/beat count changed for {ref['name']}")
    delta = {key: 100*(row[key]/ref[key]-1) for key in
             ("cycles", "read_latency_cycles", "write_latency_cycles", "bytes_per_cycle")}
    rows.append(dict(name=ref["name"], percent_change=delta))
    print(ref["name"]+": "+", ".join(f"{key} {value:+.2f}%" for key,value in delta.items()))
args.output.parent.mkdir(parents=True,exist_ok=True)
args.output.write_text(json.dumps(dict(reference=str(args.reference),candidate=str(args.candidate),
    scenarios=rows,note="Lower latency/cycles and higher bytes/cycle are better. PPA is separate."),indent=2)+"\n")

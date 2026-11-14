"""Check the flattened generic netlist for external data-input/output paths.

Flip-flop Q pins terminate backward traversal. Reset is the only permitted
combinational external dependency. This is structural evidence, not STA.
"""
import json
from pathlib import Path
import sys


def check(path):
    module = json.loads(Path(path).read_text())["modules"]["axi_interconnect_top"]
    primary = {}
    outputs = []
    for name, port in module["ports"].items():
        if port["direction"] == "input":
            for bit in port["bits"]:
                if isinstance(bit, int):
                    primary[bit] = name
        elif port["direction"] == "output":
            outputs.extend(port["bits"])
    dependencies = {}
    for cell in module["cells"].values():
        sequential = "DFF" in cell["type"]
        inputs = [bit for name, bits in cell["connections"].items()
                  if cell["port_directions"][name] == "input" for bit in bits]
        for name, bits in cell["connections"].items():
            if cell["port_directions"][name] == "output":
                for bit in bits:
                    if isinstance(bit, int):
                        dependencies[bit] = [] if sequential else inputs
    reached = set()
    pending = list(outputs)
    seen = set()
    while pending:
        bit = pending.pop()
        if not isinstance(bit, int) or bit in seen:
            continue
        seen.add(bit)
        if bit in primary:
            reached.add(primary[bit])
        pending.extend(dependencies.get(bit, []))
    bad = reached - {"rst_n"}
    if bad:
        raise RuntimeError("Combinational external path from: "+", ".join(sorted(bad)))
    return dict(checked_output_bits=len(outputs), allowed_input_dependencies=sorted(reached),
                status="PASS: no combinational external data-input/output paths")


if __name__ == "__main__":
    print(json.dumps(check(sys.argv[1] if len(sys.argv) > 1 else "build/generic_netlist.json"), indent=2))

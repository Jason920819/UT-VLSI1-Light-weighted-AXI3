"""VCS architectural regression with independent per-direction accounting.

The frozen testbench file is never edited. Models, byte scoreboard helpers,
stability assertions and seven fault injectors are copied without changes;
the additional workload has a capacity-aware monitor and entry point.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
SEEDS = [1, 7, 42, 2026, 920819]
FAULTS = ["WID", "WLAST", "BID", "RID", "RLAST", "BRESP", "RRESP"]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--profile", type=int, choices=range(8), required=True)
    p.add_argument("--output", required=True)
    p.add_argument("--coverage", action="store_true")
    p.add_argument("--source", help="Read immutable RTL from this checkout; keep this runner and workload")
    p.add_argument("--baseline", action="store_true", help="Original baseline has no architecture controls")
    p.add_argument("--seeds", type=int, nargs="+", default=SEEDS)
    p.add_argument("--final", action="store_true", help="Run additional directed checks and common measured workloads")
    p.add_argument("--netlist", help="Run zero-delay mapped/routed gate functionality; not SDF timing")
    a = p.parse_args()
    assert not a.baseline or a.profile == 0
    src = Path(a.source).resolve() if a.source else ROOT
    os.chdir(str(ROOT))
    out = Path(a.output).resolve()
    out.mkdir(parents=True, exist_ok=False)
    (out/"runner_snapshot.py").write_bytes(Path(__file__).read_bytes())
    reference = json.loads((ROOT/"results/baseline_v1/benchmark.json").read_text())
    for name in ["tb/tb_axi_interconnect.sv", "tb/axi_if_record_harness.sv",
                 "rtl/files.f", "scripts/run_regression.py"]:
        assert sha(ROOT/name)==reference["source_sha256"][name], "Frozen workload changed: "+name
    original = (ROOT / "tb/tb_axi_interconnect.sv").read_text()
    start = original.index("  // Transaction accounting is independent")
    end = original.index("  // Temporal assertions check", start)
    source = original[:start] + (ROOT / "tb/architecture/monitor.svh").read_text() + "\n" + original[end:]
    pos = source.index("  initial begin\n    clk=0;")
    source = source[:pos] + (ROOT / "tb/architecture/tasks.svh").read_text() + "\n" + source[pos:]
    marker = "    reset_fabric();\n    if (fault != 0) fault_test();"
    assert source.count(marker) == 1
    source = source.replace(marker, "    reset_fabric();\n" +
                            (ROOT / "tb/architecture/entry.svh").read_text() +
                            "\n    if (fault != 0) fault_test();")
    if a.baseline:
        source = source.replace("  import axi3_pkg::*;", "  import axi3_pkg::*;\n" +
            "  localparam int ARCH_PROFILE=0;\n  localparam bit ARCH_SPLIT_RW=0, ARCH_EARLY_RELEASE=0, ARCH_FAST_HANDOFF=0;")
    if a.final:
        source = source.replace("  // Each slave accepts", (ROOT/"tb/final/observer.svh").read_text()+"\n  // Each slave accepts", 1)
        source = source.replace("    rst_n = 1;", "    rst_n = 1;\n    if(final_mode) f_schedule_epoch=cycle;", 1)
        source = source.replace("    cycle <= cycle+1;", "    final_observe();\n    cycle <= cycle+1;", 1)
        source = source.replace("cycle > 60000", "cycle > 2000000")
        source = source.replace("  task automatic arch_wstream", (ROOT/"tb/final/audit_tasks.svh").read_text()+"\n"+
                                (ROOT/"tb/final/tasks.svh").read_text()+"\n  task automatic arch_wstream", 1)
        source = source.replace("    arch_overlap_cycles=0;", "    final_init();\n    if ($test$plusargs(\"FINAL_TEST\")) final_test();\n    if ($test$plusargs(\"FINAL_BENCH\")) final_bench();\n    arch_overlap_cycles=0;", 1)
    if a.final:
        for old,new in [
            ("!force_aw_stall && (benchmark || ($urandom_range(0,3) != 0))", "!force_aw_stall && (benchmark || (final_mode ? final_gate(s,0,cycle):($urandom_range(0,3) != 0)))"),
            ("!force_ar_stall && (benchmark || ($urandom_range(0,3) != 0))", "!force_ar_stall && (benchmark || (final_mode ? final_gate(s,1,cycle):($urandom_range(0,3) != 0)))"),
            ("wb[s] && (benchmark || ($urandom_range(0,3) != 0))", "wb[s] && (benchmark || (final_mode ? final_gate(s,2,cycle):($urandom_range(0,3) != 0)))"),
            ("!sp[s].rvalid && (benchmark || ($urandom_range(0,3) != 0))", "!sp[s].rvalid && (benchmark || (final_mode ? final_gate(s,3,cycle):($urandom_range(0,3) != 0)))")]:
            assert old in source
            source=source.replace(old,new)
    generated = out / "tb_arch_generated.sv"
    generated.write_text(source)
    report = dict(profile=a.profile, seeds=a.seeds, baseline=a.baseline, coverage_requested=a.coverage,
                  status="RUNNING", tests=[], commands=[],
                  reference_commit="6f6a4efaba8e7e7a56d3232e106e77614069f609",
                  source_sha256={n: sha(src/n) for n in (src/"rtl/files.f").read_text().splitlines() if n.strip()},
                  frozen_testbench_sha256=sha(ROOT/"tb/tb_axi_interconnect.sv"),
                  generated_testbench_sha256=sha(generated), runner_sha256=sha(Path(__file__)),
                  supplementary_sha256={str(f.relative_to(ROOT)): sha(f) for f in sorted((ROOT/"tb/architecture").glob("*"))})
    report["source_commit"] = subprocess.check_output(["git","-C",str(src),"rev-parse","HEAD"],universal_newlines=True).strip()
    report["final_workload_sha256"] = {str(f.relative_to(ROOT)):sha(f) for f in sorted((ROOT/"tb/final").glob("*"))} if a.final else {}
    report["checkout_commit"] = subprocess.check_output(["git","rev-parse","HEAD"],universal_newlines=True).strip()
    (out/"rtl_changes.patch").write_bytes(subprocess.check_output(["git","diff","HEAD","--","rtl"]))

    def save():
        (out / "summary.json").write_text(json.dumps(report, indent=2)+"\n")

    def run(cmd, name, marker, fault=None):
        cmd = [str(c) for c in cmd]
        start_time = time.monotonic()
        result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                universal_newlines=True, timeout=600)
        output = result.stdout
        (out / (name+".log")).write_text("# command: " + " ".join(shlex.quote(c) for c in cmd) +
                                        "\n# returncode: " + str(result.returncode) + "\n" + output)
        report["commands"].append(dict(command=cmd, log=name+".log", returncode=result.returncode,
                                       elapsed_seconds=time.monotonic()-start_time))
        if fault:
            found = set(re.findall(r"AXI_PROTOCOL_([A-Z]+):", output))
            ok = result.returncode in (0,1) and found=={fault} and "failed at" in output and "maximum allowed limit (1)" in output
            ok = ok and not re.search(r"Watchdog|watchdog|FAULT_NOT_DETECTED|Fatal|Error-\[", output)
        else:
            ok = result.returncode==0 and marker in output and not re.search(
                r"(?m)^Error|^Fatal|failed at|[Ww]atchdog|AXI_PROTOCOL_", output)
        item = dict(name=name, status="PASS" if ok else "FAIL", log=name+".log")
        if name.startswith("seed_"):
            m = re.search(r"ARCH_COUNTS addresses=(\d+) writes=(\d+) reads=(\d+) overlap=(\d+) peak=(\d+)", output)
            item["counts"] = list(map(int,m.groups())) if m else None
            item["head_of_line"] = [dict(direction=d,held_completion_cycle=int(c),other_completion_cycle=int(o))
                                   for d,c,o in re.findall(r"ARCH_HOL,\s*(read|write),(\d+),(\d+)",output)]
            ok = ok and m is not None and item["counts"][:3]==[675,336,339]
            item["status"] = "PASS" if ok else "FAIL"
        report["tests"].append(item)
        save()
        print(item, flush=True)
        if not ok:
            raise RuntimeError(name + " failed; see " + str(out))
        return output

    defines = ["+define+AXI3_ARCH_PROFILE="+str(a.profile)]
    filelist=out/"rtl.f"
    filelist.write_text("\n".join(str(src/n) for n in (src/"rtl/files.f").read_text().splitlines() if n.strip())+"\n")
    base = ["vcs", "-full64", "-sverilog", "-assert", "svaext+enable_hier",
            "-timescale=1ns/1ps"] + defines + ["-f", filelist]
    if a.netlist:
        assert not a.coverage, "Gate coverage is outside this runner's RTL coverage scope"
        netlist=Path(a.netlist).resolve()
        physical_manifest=netlist.parent.parent/"manifest.json"
        if physical_manifest.is_file():
            physical=json.loads(physical_manifest.read_text())
            assert physical["architecture_profile"]==a.profile, "Netlist/profile mismatch"
            assert all(physical["source_sha256"][n]==h for n,h in report["source_sha256"].items()), "RTL/netlist source mismatch"
        source=netlist.read_text()
        source,n=re.subn(r"\bmodule\s+axi_interconnect_top\b","module axi_interconnect_top_mapped",source,count=1)
        assert n==1
        (out/"mapped_renamed.v").write_text(source)
        (out/"adapter.sv").write_text('''module axi_interconnect_top (
 input logic clk,rst_n,
 input axi3_pkg::m_req_t m_req_i [0:1], output axi3_pkg::m_rsp_t m_rsp_o [0:1],
 output axi3_pkg::s_req_t s_req_o [0:1], input axi3_pkg::s_rsp_t s_rsp_i [0:1]);
 wire [283:0] mp; wire [481:0] sq;
 assign {m_rsp_o[0],m_rsp_o[1]}=mp; assign {s_req_o[0],s_req_o[1]}=sq;
 axi_interconnect_top_mapped gates(.clk(clk),.rst_n(rst_n),
 .m_req_i({m_req_i[0],m_req_i[1]}),.m_rsp_o(mp),
 .s_req_o(sq),.s_rsp_i({s_rsp_i[0],s_rsp_i[1]}));
 endmodule
''')
        base=base[:-2]+[src/"rtl/common/axi3_pkg.sv",src/"rtl/common/axi3_if.sv",
             src/"rtl/common/axi_arbiter.sv",src/"rtl/common/axi_master_tracker.sv",
             "/usr/local/packages/FreePDK45/osu_soc/lib/files/gscl45nm.v",
             out/"mapped_renamed.v",out/"adapter.sv",src/"rtl/axi_interconnect_if_top.sv",
             "+nospecify","+notimingcheck"]
        report["netlist"]=str(netlist)
        report["netlist_sha256"]=sha(netlist)
        report["simulation_mode"]="zero-delay gate functionality; cell timing checks disabled; not timing verification"
        isolation=(ROOT/"tb/tb_axi_isolation.sv").read_text()
        settle="    saved_m=drive_m; saved_s=drive_s;"
        assert isolation.count(settle)==1
        # The manual-clock bench can snapshot before rst_n's gate delta chain
        # settles. Wait before the snapshot, retaining every perturbation and
        # comparison after it; do not change the registered-boundary criterion.
        isolation=isolation.replace(settle,"    #1; // Settle gates before taking the unchanged-input snapshot.\n"+settle)
        (out/"tb_gate_isolation.sv").write_text(isolation)
        report["gate_isolation_pre_snapshot_settle_ns"]=1
        report["gate_isolation_source_sha256"]=sha(out/"tb_gate_isolation.sv")
    else:
        report["simulation_mode"]="RTL with protocol assertions enabled"
    try:
        run(["vcs","-ID"], "tool_version", "T-2022")
        for top, inputs in [("tb_arch_controls",["tb/architecture/tb_arch_controls.sv"]),
                            ("tb_axi_isolation",[out/"tb_gate_isolation.sv" if a.netlist else "tb/tb_axi_isolation.sv"]),
                            ("tb_axi_interconnect",["tb/axi_if_record_harness.sv",generated])]:
            if a.baseline and top=="tb_arch_controls":
                top="tb_axi_controls"
                inputs=["tb/tb_axi_controls.sv"]
            exe = out / top
            cmd = base + inputs + ["-top",top,"-o",exe,"-Mdir="+str(out/(top+"_csrc"))]
            if a.coverage and top=="tb_axi_interconnect":
                hier=out/"coverage.hier";hier.write_text("+tree tb_axi_interconnect.dut 0\n")
                cmd += ["-cm","line+cond+tgl+fsm+branch+assert","-cm_dir",str(out/"positive.vdb"),"-cm_hier",hier]
            run(cmd,top+"_compile","CPU time:")
            if top!="tb_axi_interconnect":
                run([exe,"+ntb_random_seed=1","-assert","finish_maxfail=1"],top,
                    "PASS architecture controls" if top=="tb_arch_controls" else ("PASS controls:" if top=="tb_axi_controls" else "PASS isolation:"))
        exe=out/"tb_axi_interconnect"
        # Use the unmodified baseline monitor for injected malformed traffic;
        # the supplementary scoreboard also rejects bad WID/LAST and could
        # otherwise terminate before the DUT's named assertion is recorded.
        frozen=out/"frozen_simv"
        run(base+["tb/axi_if_record_harness.sv","tb/tb_axi_interconnect.sv",
                  "-top","tb_axi_interconnect","-o",frozen,"-Mdir="+str(out/"frozen_csrc")],
            "frozen_compile","CPU time:")
        cov = ["-cm","line+cond+tgl+fsm+branch+assert","-cm_dir",out/"positive.vdb"] if a.coverage else []
        for seed in a.seeds:
            run([exe,"+ARCH_TEST","+SEED="+str(seed),"+ntb_random_seed="+str(seed),"-assert","finish_maxfail=1"]+
                cov+(["-cm_name","seed_"+str(seed)] if a.coverage else []),"seed_"+str(seed),"PASS architecture seed=")
        if a.final:
            for seed in a.seeds:
                final_cov=cov+["-cm_name","final_seed_"+str(seed)] if a.coverage else []
                run(
                    [exe,"+FINAL_TEST","+SEED="+str(seed),"+ntb_random_seed="+str(seed),"-assert","finish_maxfail=1"]+
                    final_cov,"final_seed_"+str(seed),"PASS final directed")
            final_cov=cov+["-cm_name","final_benchmark"] if a.coverage else []
            run(
                [exe,"+FINAL_BENCH","+BENCH","+SEED=1","+ntb_random_seed=1","-assert","finish_maxfail=1"]+
                final_cov,"final_benchmark","PASS final benchmark")
        output=run([exe,"+ARCH_BENCH","+BENCH","+SEED=1","+ntb_random_seed=1","-assert","finish_maxfail=1"]+
                   cov+(["-cm_name","benchmark"] if a.coverage else []),"architecture_benchmark","PASS architecture benchmark")
        report["benchmark"]=[]
        for line in output.splitlines():
            if line.startswith("ARCH_BENCH,"):
                _,name,*values=line.split(",")
                tx,cycles,reads,writes,rs,ws,beats,overlap,read_e2e,write_e2e=map(int,values)
                report["benchmark"].append(dict(name=name,transactions=tx,cycles=cycles,reads=reads,writes=writes,
                    read_latency_cycles=rs/reads if reads else None,write_latency_cycles=ws/writes if writes else None,transferred_beats=beats,
                    read_offer_to_completion_cycles=read_e2e/reads if reads else None,
                    write_offer_to_completion_cycles=write_e2e/writes if writes else None,
                    bytes_per_cycle=beats*16/cycles,overlap_cycles=overlap))
        assert len(report["benchmark"])==9
        report["head_of_line_benchmark"]=[dict(direction=d,held_completion_cycle=int(c),other_completion_cycle=int(o))
                                          for d,c,o in re.findall(r"ARCH_HOL,\s*(read|write),(\d+),(\d+)",output)]
        assert len(report["head_of_line_benchmark"])==2
        fixed_output=run([frozen,"+BENCH","+SEED=1","+ntb_random_seed=1","-assert","finish_maxfail=1"],
                         "fixed_benchmark","PASS deterministic benchmark")
        report["fixed_benchmark"]=[]
        for line in fixed_output.splitlines():
            if line.startswith("BENCH,"):
                _,name,*values=line.split(",")
                tx,cycles,reads,writes,rs,ws,beats=map(int,values)
                report["fixed_benchmark"].append(dict(name=name,transactions=tx,cycles=cycles,reads=reads,writes=writes,
                    read_latency_cycles=rs/reads,write_latency_cycles=ws/writes,transferred_beats=beats,bytes_per_cycle=beats*16/cycles))
        assert len(report["fixed_benchmark"])==4
        for observed,expected in zip(report["fixed_benchmark"],reference["scenarios"]):
            assert all(observed[k]==expected[k] for k in ["name","transactions","reads","writes","transferred_beats"])
        if not a.profile & 4:
            for seed in a.seeds:
                run([frozen,"+SEED="+str(seed),"+ntb_random_seed="+str(seed),"-assert","finish_maxfail=1"],
                    "frozen_seed_"+str(seed),"PASS seed=")
        else:
            report["frozen_capacity_suite"]="NOT_RUN: one-total-outstanding expectations do not describe split read/write mode"
        if a.netlist:
            report["protocol_faults"]="NOT_RUN: synthesized DUT contains no simulation-only protocol assertions"
        else:
            for fault,name in enumerate(FAULTS,1):
                cmd=[frozen,"+FAULT="+str(fault),"+SEED=1","+ntb_random_seed=1","-assert","finish_maxfail=1"]
                run(cmd,"fault_"+name,"",fault=name)
        if a.coverage:
            run(["urg","-dir",out/"positive.vdb","-format","both","-report",out/"coverage"],"urg","Report directory generated")
            assert (out/"coverage/dashboard.txt").is_file()
        report["status"]="PASS"
    except Exception:
        report["status"]="FAIL"
        raise
    finally:
        save()


if __name__ == "__main__":
    main()

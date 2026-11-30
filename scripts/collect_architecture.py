"""Archive compact, auditable evidence for all eight LRC architecture profiles."""
import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import shutil
import tarfile

NAMES=["reference","fast","early","fast_early","split","fast_split","early_split","all"]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--runs",required=True)
    p.add_argument("--output",required=True)
    a=p.parse_args();runs=Path(a.runs).resolve();out=Path(a.output).resolve()
    out.mkdir(parents=True,exist_ok=False)
    raw_hashes={};rows=[]

    def copy(src,dest):
        dest=out/dest;dest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(str(src),str(dest))

    with tarfile.open(str(out/"raw_tool_transcripts.tar.gz"),"w:gz") as raw:
        for profile,name in enumerate(NAMES):
            d=runs/"ppa"/("p%d"%profile)
            physical=json.loads((d/"manifest.json").read_text())
            assert physical["architecture_profile"]==profile
            assert len(physical["stages"])==2 and all(s["status"]=="PASS" for s in physical["stages"])
            rtl=runs/("release_p%d"%profile)
            functional=json.loads((rtl/"summary.json").read_text())
            assert functional["status"]=="PASS" and functional["profile"]==profile
            assert all(physical["source_sha256"][n]==h for n,h in functional["source_sha256"].items())
            if rows:
                assert physical["library_sha256"]==rows[0]["library_sha256"]
                assert functional["source_sha256"]==rows[0]["source_sha256"]
            dest=Path("ppa")/("p%d_%s"%(profile,name))
            copy(d/"manifest.json",dest/"manifest.json")
            for stage in ["synth","apr"]:
                for f in [d/stage/"console.log"]+sorted((d/stage).glob("timing_*/*.gz")):
                    if not f.is_file():continue
                    key=str(dest/stage/f.relative_to(d/stage))
                    data=f.read_bytes()
                    info=tarfile.TarInfo(key);info.size=len(data);info.mode=0o644;info.mtime=0
                    raw.addfile(info,io.BytesIO(data));raw_hashes[key]=sha(f)
                for n in ["area.rpt","constraints.rpt","check_design.rpt","check_timing.rpt",
                          "resources.rpt","mapped.sdc","drc.rpt","connectivity.rpt"]:
                    if (d/stage/n).is_file():copy(d/stage/n,dest/stage/n)
            reports={}
            for mode in ["setup","hold"]:
                for f in (d/"apr"/("timing_"+mode)).glob("*summary.gz"):
                    text=gzip.open(str(f),"rt").read();reports[mode]=text
                    target=out/dest/"apr"/(mode+"_summary.rpt");target.write_text(text)
                f=next((d/"apr"/("timing_"+mode)).glob("*_all*.tarpt.gz"))
                text=gzip.open(str(f),"rt").read()
                # Preserve the complete first path; all twenty raw paths are in the tarball.
                text=re.split(r"(?m)^Path 2:",text)[0]
                (out/dest/"apr"/(mode+"_worst_path.rpt")).write_text(text)
            setup,hold=[float(re.search(r"WNS \(ns\):\|\s*([-.0-9]+)",reports[m]).group(1)) for m in ["setup","hold"]]
            cap,tran=[int(re.search(r"\|\s*"+m+r"\s*\|\s*(\d+)",reports["setup"]).group(1)) for m in ["max_cap","max_tran"]]
            geometry="No DRC violations were found" in (d/"apr/drc.rpt").read_text()
            connectivity="Found no problems or warnings." in (d/"apr/connectivity.rpt").read_text()
            mapped=(d/"apr/routed.v").read_text()
            excluded=not any(re.search(r"(?m)^\s*"+c+r"\s",mapped) for c in physical["configuration"]["excluded_cells"])
            area=re.search(r"(?m)^axi_interconnect_top\s+(\d+)\s+([.0-9]+)",(d/"apr/area.rpt").read_text())
            synth_area=float(re.search(r"Total cell area:\s*([.0-9]+)",(d/"synth/area.rpt").read_text()).group(1))
            row=dict(profile=profile,name=name,source_sha256=functional["source_sha256"],library_sha256=physical["library_sha256"],
                     clock_ns=physical["clock_ns"],synth_cell_area_um2=synth_area,routed_cell_area_um2=float(area.group(2)),
                     routed_instances=int(area.group(1)),routed_flip_flops=len(re.findall(r"(?m)^\s*DFF\w+\s",mapped)),
                     setup_wns_ns=setup,hold_wns_ns=hold,max_cap_nets=cap,max_transition_nets=tran,
                     geometry_drc_zero=geometry,connectivity_clean=connectivity,excluded_cells_absent=excluded,
                     physical_checks="PASS" if setup>=0 and hold>=0 and cap==0 and tran==0 and geometry and connectivity and excluded else "FAIL",
                     netlist_sha256=sha(d/"apr/routed.v"),rtl_status=functional["status"],rtl_checks=len(functional["tests"]),
                     benchmark=functional["benchmark"],fixed_benchmark=functional["fixed_benchmark"],
                     head_of_line_benchmark=functional["head_of_line_benchmark"])
            rows.append(row)
            for f in sorted(rtl.iterdir()):
                if f.is_file() and f.suffix in [".log",".json",".patch",".py"]:
                    copy(f,Path("rtl")/("p%d_%s"%(profile,name))/f.name)
            if (rtl/"coverage").is_dir():
                for f in (rtl/"coverage").glob("*.txt"):
                    copy(f,Path("rtl")/("p%d_%s"%(profile,name))/"coverage"/f.name)
            # Keep exact measured generated stimuli for the reference and recommendation.
            if profile in [0,7]:
                copy(rtl/"tb_arch_generated.sv",Path("rtl")/("p%d_%s"%(profile,name))/"tb_arch_generated.sv")
        for profile in [0,3,6,7]:
            d=runs/("release_gate_p%d"%profile)
            gate=json.loads((d/"summary.json").read_text())
            assert gate["status"]=="PASS" and gate["profile"]==profile
            assert gate["netlist_sha256"]==rows[profile]["netlist_sha256"]
            assert gate["benchmark"]==rows[profile]["benchmark"]
            rows[profile]["routed_gate_status"]="PASS"
            for f in d.iterdir():
                if f.is_file() and f.suffix in [".log",".json",".py"]:
                    copy(f,Path("gate")/("p%d"%profile)/f.name)
            copy(d/"tb_gate_isolation.sv",Path("gate")/("p%d"%profile)/"tb_gate_isolation.sv")
    for row in rows:
        row["area_change_percent"]=100*(row["routed_cell_area_um2"]/rows[0]["routed_cell_area_um2"]-1)
        for b,ref in zip(row["benchmark"],rows[0]["benchmark"]):
            assert all(b[k]==ref[k] for k in ["name","transactions","reads","writes","transferred_beats"])
            b["throughput_gain_percent"]=100*(b["bytes_per_cycle"]/ref["bytes_per_cycle"]-1)
    for label,files in {
        "scoreboard_fault_probe":[runs/"reference/fault_WID.log",runs/"reference/summary.json"],
        "gate_snapshot_race":[runs/"gate_p0/tb_axi_isolation.log",runs/"gate_p0/summary.json"]}.items():
        for f in files:copy(f,Path("resolved_probes")/label/f.name)
    compatibility=runs/"baseline_compatibility"
    assert json.loads((compatibility/"summary.json").read_text())["status"]=="PASS"
    for f in compatibility.iterdir():
        if f.is_file() and f.suffix in [".log",".json",".patch"]:
            copy(f,Path("baseline_compatibility")/f.name)
    (out/"raw_transcript_SHA256SUMS.json").write_text(json.dumps(raw_hashes,indent=2)+"\n")
    (out/"comparison.json").write_text(json.dumps(rows,indent=2)+"\n")
    (out/"SHA256SUMS.json").write_text(json.dumps({str(f.relative_to(out)):sha(f) for f in sorted(out.rglob("*")) if f.is_file()},indent=2)+"\n")
    print("Archived eight RTL/PPA configurations and four routed gate regressions in "+str(out))
    for row in rows:print(row["profile"],row["routed_cell_area_um2"],row["physical_checks"])


if __name__=="__main__":
    main()

"""Snapshot RTL and run a reproducible nominal FreePDK45 synthesis/APR experiment.

Use a fresh output directory. Source libraries are referenced, never modified.
The nominal timing and default-stack RC model are educational, not foundry signoff.
"""
import argparse,hashlib,json,os,subprocess,re,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
LIB=Path('/usr/local/packages/FreePDK45/osu_soc/lib/files')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--source',default=str(ROOT));p.add_argument('--output',required=True)
 p.add_argument('--clock-ns',type=float,default=6.0);p.add_argument('--max-beats',type=int,choices=[2,4],default=2)
 p.add_argument('--stage',choices=['all','synth','apr'],default='all')
 p.add_argument('--arch-profile',type=int,choices=range(8),default=0)
 a=p.parse_args();src=Path(a.source).resolve();out=Path(a.output).resolve()
 if a.stage=='apr':
  manifest=json.loads((out/'manifest.json').read_text())
  assert manifest['clock_ns']==a.clock_ns and manifest['max_success_beats']==a.max_beats
  assert manifest.get('architecture_profile',0)==a.arch_profile
 else:
  out.mkdir(parents=True,exist_ok=False);snapshot=out/'source'
  names=(src/'rtl/files.f').read_text().splitlines()+['rtl/files.f']
  for name in names:
   if not name.strip():continue
   dest=snapshot/name;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes((src/name).read_bytes())
  manifest=dict(source_directory=str(src),source_sha256={name:sha(src/name) for name in names if name.strip()},clock_ns=a.clock_ns,max_success_beats=a.max_beats,
   library_sha256={f:sha(LIB/f) for f in ['gscl45nm.lib','gscl45nm.db','gscl45nm.lef']},
   flow_sha256={p.name:sha(p) for p in (ROOT/'flow/lrc').glob('*.tcl')},
   architecture_profile=a.arch_profile,
   configuration=dict(corner='typical, 1.1 V, 27 C',io_delay_ns=0.2,output_load_pf=0.005,clock_uncertainty_ns=0.05,core_utilization=0.45,core_margin_um=12,local_cpus=2,clock_tree_target_slew_ns=0.15,rc='Innovus basic default cap table + LEF resistance; not signoff',excluded_cells=json.loads((ROOT/'flow/lrc/unusable_cells.json').read_text())),stages=[])
  (out/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
 env=os.environ.copy();env.update(AXI3_ROOT=str(out/'source'),AXI3_CLOCK_NS=str(a.clock_ns),AXI3_MAX_BEATS=str(a.max_beats))
 env.update(AXI3_SYNTH=str(out/'synth'))
 env['AXI3_ARCH_PROFILE']=str(a.arch_profile)
 for stage in (['synth','apr'] if a.stage=='all' else [a.stage]):
  dest=out/stage;dest.mkdir(exist_ok=False);env['AXI3_OUT']=str(dest)
  cmd=(['dc_shell','-f',str(ROOT/'flow/lrc/synth.tcl')] if stage=='synth' else ['innovus','-no_gui','-overwrite','-files',str(ROOT/'flow/lrc/apr.tcl'),'-log','innovus'])
  start=time.monotonic()
  with (dest/'console.log').open('w') as log:
   r=subprocess.run(cmd,cwd=str(dest),env=env,stdout=log,stderr=subprocess.STDOUT,timeout=2400)
  text=(dest/'console.log').read_text();marker='AXI3_SYNTHESIS_COMPLETE' if stage=='synth' else 'AXI3_APR_COMPLETE'
  ok=r.returncode==0 and marker in text and not re.search(r'(?m)^Error:|\*\*ERROR:',text)
  required = (["mapped.v","mapped.sdc","area.rpt","timing.rpt"] if stage=='synth' else
              ["routed.v","routed.spef","routed.sdf","routed.def","area.rpt","drc.rpt","connectivity.rpt"])
  artifacts_ok=all((dest/n).is_file() and (dest/n).stat().st_size>0 for n in required)
  if stage=='synth':
   artifacts_ok=artifacts_ok and bool(re.search(r'Total cell area:',(dest/'area.rpt').read_text()))
  ok=ok and artifacts_ok
  manifest['stages'].append(dict(stage=stage,command=cmd,returncode=r.returncode,elapsed_seconds=time.monotonic()-start,status='PASS' if ok else 'FAIL',artifacts_nonempty=artifacts_ok,flow_sha256=sha(ROOT/'flow/lrc'/('synth.tcl' if stage=='synth' else 'apr.tcl'))))
  (out/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n');print(stage,manifest['stages'][-1]['status'],str(out),flush=True)
  if not ok:raise RuntimeError(stage+' failed; see '+str(dest/'console.log'))
if __name__=='__main__':main()

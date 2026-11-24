"""Zero-delay VCS regression of a mapped/routed fabric with frozen stimuli.

Cell timing/specify checks are disabled only for zero-delay gate functionality;
RTL regressions retain every protocol assertion. This does not replace STA/SDF.
"""
import argparse,json,re,subprocess,os,hashlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--netlist',required=True)
 p.add_argument('--output',required=True)
 p.add_argument('--sdf',help='Enable maximum-delay SDF and cell timing checks')
 p.add_argument('--profile',type=int,choices=range(8),default=0)
 p.add_argument('--benchmark-only',action='store_true',help='Run only the frozen benchmark, not shared-capacity scenarios')
 a=p.parse_args();os.chdir(str(ROOT))
 net=Path(a.netlist).resolve();out=Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False)
 source=net.read_text();source,n=re.subn(r'\bmodule\s+axi_interconnect_top\b','module axi_interconnect_top_mapped',source,count=1)
 assert n==1
 (out/'mapped_renamed.v').write_text(source)
 (out/'adapter.sv').write_text('''module axi_interconnect_top (
 input logic clk,rst_n,
 input axi3_pkg::m_req_t m_req_i [0:1],
 output axi3_pkg::m_rsp_t m_rsp_o [0:1],
 output axi3_pkg::s_req_t s_req_o [0:1],
 input axi3_pkg::s_rsp_t s_rsp_i [0:1]);
 wire [283:0] mp;
 wire [481:0] sq;
 assign {m_rsp_o[0],m_rsp_o[1]}=mp;
 assign {s_req_o[0],s_req_o[1]}=sq;
 axi_interconnect_top_mapped gates(.clk(clk),.rst_n(rst_n),
 .m_req_i({m_req_i[0],m_req_i[1]}),.m_rsp_o(mp),
 .s_req_o(sq),.s_rsp_i({s_rsp_i[0],s_rsp_i[1]}));
 endmodule
''')
 if a.sdf:
  original_sdf=Path(a.sdf).resolve()
  # Match only the renamed adapter root type; retain every delay/check value.
  sdf_text=original_sdf.read_text()
  sdf_text,n=re.subn(r'\(CELLTYPE\s+"axi_interconnect_top"\)',
                    '(CELLTYPE "axi_interconnect_top_mapped")',sdf_text,count=1)
  assert n==1
  sdf_path=out/'adapted_root.sdf';sdf_path.write_text(sdf_text)
  sdf=str(sdf_path)
  (out/'annotate.sv').write_text('module gate_sdf_annotation; initial begin\n'+
    '$sdf_annotate("'+sdf+'", tb_axi_interconnect.dut.gates,,"'+str(out/'dut_sdf.log')+'","MAXIMUM");\n'+
    '$sdf_annotate("'+sdf+'", tb_axi_interconnect.wrapper_check.u_wrapper.u_core.gates,,"'+str(out/'wrapper_sdf.log')+'","MAXIMUM");\n'+
    'end endmodule\n')
 tests=[]
 def run(cmd,name,marker):
  r=subprocess.run([str(x) for x in cmd],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,universal_newlines=True,timeout=600)
  if a.sdf and re.search(r'Timing violation|SDF Error|SDF Warning',r.stdout):
   r.stdout += '\nError: SDF annotation or timing check failed\n'
  (out/(name+'.log')).write_text('# command: '+repr([str(x) for x in cmd])+'\n# returncode: '+str(r.returncode)+'\n'+r.stdout)
  ok=(r.returncode==0 and marker in r.stdout and not re.search(r'(?m)^Error|^Fatal|failed at|Watchdog',r.stdout))
  tests.append(dict(name=name,status='PASS' if ok else 'FAIL',returncode=r.returncode))
  print(tests[-1],flush=True)
  if not ok: raise RuntimeError(name+' failed; see '+str(out))
 cmd=['vcs','-full64','-sverilog','-assert','svaext+enable_hier',
      '-timescale=1ns/1ps','+define+AXI3_ARCH_PROFILE='+str(a.profile),'rtl/common/axi3_pkg.sv','rtl/common/axi3_if.sv',
      '/usr/local/packages/FreePDK45/osu_soc/lib/files/gscl45nm.v',out/'mapped_renamed.v',out/'adapter.sv',
      'rtl/axi_interconnect_if_top.sv','tb/axi_if_record_harness.sv','tb/tb_axi_interconnect.sv',
      '-top','tb_axi_interconnect','-o',out/'simv','-Mdir='+str(out/'csrc')]
 if a.sdf:
  cmd += [out/'annotate.sv','-top','gate_sdf_annotation','+neg_tchk']
 else:
  cmd += ['+nospecify','+notimingcheck']
 report=dict(netlist=str(net),netlist_sha256=hashlib.sha256(net.read_bytes()).hexdigest(),mode='maximum-delay SDF gate simulation' if a.sdf else 'zero-delay functional gate simulation',profile=a.profile,scope='frozen benchmark only' if a.benchmark_only else 'shared-capacity suite',tests=tests,status='RUNNING')
 try:
  run(cmd,'compile','CPU time:')
  for seed in ([] if a.benchmark_only else [1,7,42,2026,920819]):
   run([out/'simv','+SEED='+str(seed),'+ntb_random_seed='+str(seed),'-assert','finish_maxfail=1'],'seed_'+str(seed),'PASS seed=')
  run([out/'simv','+BENCH','+SEED=1','+ntb_random_seed=1','-assert','finish_maxfail=1'],'benchmark','PASS deterministic benchmark')
  report['status']='PASS'
 except Exception:
  report['status']='FAIL';raise
 finally:
  (out/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()

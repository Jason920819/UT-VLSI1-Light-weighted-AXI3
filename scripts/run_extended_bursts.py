"""Test the optional four-beat mode with preserved baseline helpers/monitors.

The original testbench file remains untouched. A generated copy adds a separate
feature entry point; baseline mode still runs its full frozen regression.
"""
import argparse,hashlib,json,re,subprocess,os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
EXTRA_TASK=r'''
  task automatic feature_error(input int m, direction, input logic [31:0] addr, input int beats=4);
    m_a_t a;
    int old_forwarded;
    a={2'd2,addr,4'(beats-1),SIZE_FULL,BURST_INCR};
    old_forwarded=direction == 0 ? write_forwarded_m[m] : read_forwarded_m[m];
    @(negedge clk);
    if (direction == 0) begin
      driver_req[m].aw=a; driver_req[m].awvalid=1;
      do @(posedge clk); while (!mp[m].awready);
      @(negedge clk); driver_req[m].awvalid=0;
      for (int beat=0;beat<beats;beat++) begin
        driver_req[m].w={a.id,128'h1234,16'hffff,(beat == beats-1)};
        driver_req[m].wvalid=1;
        do @(posedge clk); while (!mp[m].wready);
        @(negedge clk); driver_req[m].wvalid=0;
        if (mp[m].bvalid) $fatal(1,"Feature error B before W drain");
      end
      repeat (4) @(negedge clk); driver_req[m].bready=1;
      do @(posedge clk); while (!mp[m].bvalid);
      if (mp[m].b != {a.id,RESP_SLVERR}) $fatal(1,"Feature error B mismatch");
      @(negedge clk); driver_req[m].bready=0;
    end else begin
      driver_req[m].ar=a; driver_req[m].arvalid=1;
      do @(posedge clk); while (!mp[m].arready);
      @(negedge clk); driver_req[m].arvalid=0;
      for (int beat=0;beat<beats;beat++) begin
        repeat (2) @(negedge clk); driver_req[m].rready=1;
        do @(posedge clk); while (!mp[m].rvalid);
        if (mp[m].r != {a.id,128'd0,RESP_SLVERR,(beat == beats-1)})
          $fatal(1,"Feature boundary error R mismatch");
        @(negedge clk); driver_req[m].rready=0;
      end
    end
    if ((direction == 0 ? write_forwarded_m[m] : read_forwarded_m[m]) != old_forwarded)
      $fatal(1,"Unsupported feature request forwarded to slave");
  endtask
'''
EXTRA_TASK += r'''
  task automatic feature_bench_driver(input int m,s,beats);
    for (int n=0;n<16;n++) begin
      // Keep each four-beat request aligned within a page.
      write_tx(m,s,1024+m*128+4*n,beats,n%4,1);
      read_tx(m,s,1024+m*128+4*n,beats,n%4);
    end
  endtask
  task automatic feature_bench_case(input string name, input int mode,beats);
    int c,a,rl,wl,bt,rc,wc;
    reset_fabric();
    c=cycle; a=addresses; rl=read_latency_sum; wl=write_latency_sum;
    bt=beats_total; rc=reads; wc=writes;
    if (mode == 0) feature_bench_driver(0,0,beats);
    else if (mode == 1) begin
      fork feature_bench_driver(0,0,beats); feature_bench_driver(1,1,beats); join
    end else begin
      fork feature_bench_driver(0,0,beats); feature_bench_driver(1,0,beats); join
    end
    $display("BENCH,%s,%0d,%0d,%0d,%0d,%0d,%0d,%0d",name,
      addresses-a,cycle-c,reads-rc,writes-wc,read_latency_sum-rl,write_latency_sum-wl,beats_total-bt);
  endtask
'''
FEATURE_ENTRY=r'''
    if ($test$plusargs("FEATURE_BENCH")) begin
      feature_bench_case("single_master_4beat",0,4);
      feature_bench_case("parallel_slaves_4beat",1,4);
      feature_bench_case("contended_slave_4beat",2,4);
      $display("PASS four-beat benchmark"); $finish;
    end
    if ($test$plusargs("EXTENDED_BURSTS")) begin
      if (MAX_SUCCESS_BEATS != 4) $fatal(1,"Feature requires four-beat configuration");
      for (int m=0;m<2;m++) for (int s=0;s<2;s++)
        for (int beats=1;beats<=4;beats++) for (int id=0;id<4;id++) begin
          write_tx(m,s,1000+8*id,beats,id,id%2);
          read_tx(m,s,1000+8*id,beats,id);
        end
      fork
        begin write_tx(0,0,2000,4,1,1); read_tx(0,0,2000,4,1); end
        begin write_tx(1,0,2100,3,2,0); read_tx(1,0,2100,3,2); end
      join
      fork
        begin write_tx(0,0,2200,4,0,0); read_tx(0,0,2200,4,0); end
        begin write_tx(1,1,2300,4,3,1); read_tx(1,1,2300,4,3); end
      join
      // Four beats exactly fill the end of a page/window.
      write_tx(0,0,252,4,0,0); read_tx(0,0,252,4,0);
      write_tx(1,1,4092,4,2,1); read_tx(1,1,4092,4,2);
      // Crossing a page or the slave window still rejects the whole burst.
      feature_error(0,0,32'h00000fd0); feature_error(1,1,32'h00000fd0);
      feature_error(0,0,32'h0001ffd0); feature_error(1,1,32'h0001ffd0);
      // Longer lengths remain rejected and complete their declared beats.
      for (int len=4;len<16;len++) begin
        error_tx(0,0,100+len); error_tx(1,1,100+len);
        feature_error(0,0,32'h00000800,len+1);
        feature_error(1,1,32'h00010800,len+1);
      end
      error_tx(0,0,0); error_tx(1,1,0);
      if (addresses != writes+reads) $fatal(1,"Feature lost transaction");
      $display("FEATURE COUNTS addresses=%0d writes=%0d reads=%0d",addresses,writes,reads);
      reset_fabric(); send_aw(4); send_w(0); reset_fabric();
      send_ar(4); repeat (5) @(negedge clk); reset_fabric();
      write_tx(0,1,2400,4,2,0); read_tx(0,1,2400,4,2);
      $display("PASS extended bursts seed=%0d: 1/2/3/4 beats, IDs, strobes, stalls, contention, boundary errors, reset",seed);
      $finish;
    end
'''

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--output',default='build/extended_bursts');a=p.parse_args()
 os.chdir(str(ROOT));out=(ROOT/a.output).resolve();out.mkdir(parents=True,exist_ok=False)
 source=(ROOT/'tb/tb_axi_interconnect.sv').read_text()
 marker='    reset_fabric();\n    if (fault != 0) fault_test();'
 assert source.count(marker)==1
 source=source.replace(marker,'    reset_fabric();\n'+FEATURE_ENTRY+'\n    if (fault != 0) fault_test();')
 pos=source.index('  initial begin\n    clk=0;')
 source=source[:pos]+EXTRA_TASK+'\n'+source[pos:]
 tb=out/'tb_feature_generated.sv';tb.write_text(source)
 tests=[]
 def run(cmd,name,marker):
  r=subprocess.run([str(x) for x in cmd],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,universal_newlines=True,timeout=600)
  (out/(name+'.log')).write_text('# command: '+repr([str(x) for x in cmd])+'\n# returncode: '+str(r.returncode)+'\n'+r.stdout)
  ok=r.returncode==0 and marker in r.stdout and not re.search(r'(?m)^Error|^Fatal|failed at|Watchdog',r.stdout)
  tests.append(dict(name=name,status='PASS' if ok else 'FAIL'));print(tests[-1],flush=True)
  if not ok:raise RuntimeError(name+' failed')
 report=dict(max_success_beats=4,baseline_testbench_sha256=hashlib.sha256((ROOT/'tb/tb_axi_interconnect.sv').read_bytes()).hexdigest(),generated_testbench_sha256=hashlib.sha256(tb.read_bytes()).hexdigest(),tests=tests,status='RUNNING')
 try:
  run(['vcs','-full64','-sverilog','-assert','svaext+enable_hier','+define+AXI3_MAX_BURST_BEATS=4','-timescale=1ns/1ps','-f','rtl/files.f','tb/axi_if_record_harness.sv',tb,'-top','tb_axi_interconnect','-o',out/'simv','-Mdir='+str(out/'csrc')],'compile','CPU time:')
  for seed in [1,7,42,2026,920819]:
   run([out/'simv','+EXTENDED_BURSTS','+SEED='+str(seed),'+ntb_random_seed='+str(seed),'-assert','finish_maxfail=1'],'seed_'+str(seed),'PASS extended bursts')
  run([out/'simv','+FEATURE_BENCH','+BENCH','+SEED=1','+ntb_random_seed=1','-assert','finish_maxfail=1'],'benchmark','PASS four-beat benchmark')
  for fault, marker in enumerate(["WID","WLAST","BID","RID","RLAST","BRESP","RRESP"],1):
   cmd=[out/'simv','+FAULT='+str(fault),'+SEED=1','+ntb_random_seed=1','-assert','finish_maxfail=1']
   r=subprocess.run([str(x) for x in cmd],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,universal_newlines=True,timeout=120)
   (out/('fault_'+str(fault)+'.log')).write_text(r.stdout)
   found=set(re.findall(r'AXI_PROTOCOL_([A-Z]+):',r.stdout))
   ok=(r.returncode in (0,1) and found=={marker} and 'failed at' in r.stdout and 'maximum allowed limit (1)' in r.stdout and not re.search(r'Watchdog|FAULT_NOT_DETECTED|Fatal|Error-\[',r.stdout))
   tests.append(dict(name='fault_'+marker,status='PASS' if ok else 'FAIL'))
   if not ok:raise RuntimeError('Feature fault '+marker)
  report['status']='PASS'
 except Exception:
  report['status']='FAIL';raise
 finally:(out/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()

"""Run checked fixed workloads with observation-only VCD dumping on and off.

The ordinary architecture runner first generates and verifies its unchanged
testbench. A second top observes named channel fields without driving signals.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
from variant import ROOT, CHOICES, resolve, load, source, course


def probe():
    lines = ['`timescale 1ns/1ps', 'module axi3_wave_probe;',
             'wire clk=tb_axi_interconnect.clk;',
             'wire rst_n=tb_axi_interconnect.rst_n;',
             'wire [31:0] phase=tb_axi_interconnect.f_phase;']
    fields = [('awvalid',1), ('awready',1), ('aw.id',2), ('aw.addr',32), ('aw.len',4),
              ('wvalid',1), ('wready',1), ('w.id',2), ('w.data',128), ('w.strb',16), ('w.last',1),
              ('bvalid',1), ('bready',1), ('b.id',2), ('b.resp',2),
              ('arvalid',1), ('arready',1), ('ar.id',2), ('ar.addr',32), ('ar.len',4),
              ('rvalid',1), ('rready',1), ('r.id',2), ('r.data',128), ('r.resp',2), ('r.last',1)]
    for m in range(2):
        for field, width in fields:
            response = field in ['awready','wready','bvalid','arready','rvalid'] or field.startswith(('b.','r.'))
            bundle = 'mp' if response else 'mq'
            lines.append('wire [%d:0] m%d_%s=tb_axi_interconnect.%s[%d].%s;'%
                         (width-1,m,field.replace('.','_'),bundle,m,field))
    for path, fields in [('read',['has_q','rfull_q','owner','owned']),
                         ('write',['has_q','wfull_q','bfull_q','owner','owned'])]:
        for field in fields:
            lines.append('wire [1:0] %s_%s=tb_axi_interconnect.dut.u_%s.%s;'%(path,field,path,field))
    lines += ['string wave_file;', 'initial if ($value$plusargs("WAVE_FILE=%s",wave_file)) begin',
              '$dumpfile(wave_file); $dumpvars(0,axi3_wave_probe); end',
              'always @(negedge clk) if(rst_n) begin',
              'if($test$plusargs("FINAL_BENCH")) $display("WAVE_PHASE,%0t,%0d",$time,phase);',
              'end', 'endmodule']
    return '\n'.join(lines)+'\n'


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('variant',choices=CHOICES);p.add_argument('--output',required=True)
    p.add_argument('--cache',default='/tmp/axi3-delivery-sources')
    a=p.parse_args();a.variant=resolve(a.variant)
    out=Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False)
    m=load(a.variant);src=source(m,a.cache)
    course(['python3',ROOT/'scripts/variant.py','test',a.variant,'--cache',a.cache,
            '--seeds','1','--output',out/'checked'])
    tb=out/'checked/tb_arch_generated.sv'
    observer=out/'wave_probe.sv';observer.write_text(probe())
    course(['vcs','-full64','-sverilog','-assert','svaext+enable_hier','-timescale=1ns/1ps',
            '+define+'+m['compile_defines'][0],'-f',out/'checked/rtl.f',
            ROOT/'tb/axi_if_record_harness.sv',tb,observer,
            '-top','tb_axi_interconnect','-top','axi3_wave_probe',
            '-o',out/'wave_simv','-Mdir='+str(out/'wave_csrc'),'-l',out/'wave_compile.log'])
    report=dict(variant=a.variant,source_commit=m['source_commit'],profile=m['profile'],seed=1,
                purpose='New representative waveforms; not the historical November 28 waveform',
                generated_testbench_sha256=hashlib.sha256(tb.read_bytes()).hexdigest(),
                observer_sha256=hashlib.sha256(observer.read_bytes()).hexdigest(),runs=[])
    for case,extra,marker in [('fixed',[],'PASS deterministic benchmark'),
                              ('common',['+FINAL_BENCH'],'PASS final benchmark')]:
        fingerprints=[]
        for dump in [False,True]:
            name=case+('_dump'if dump else '_nodump')
            cmd=[str(out/'wave_simv'),'+BENCH','+SEED=1','+ntb_random_seed=1',
                 '-assert','finish_maxfail=1']+extra
            if dump:cmd+=['+WAVE_FILE='+str(out/(case+'.vcd'))]
            # A direct runtime invocation still needs the course license environment.
            shell=['bash','-c','set -e\nsource /home/projects/Modules/init/bash\nmodule load synopsys/2022\nexec "$@"','axi3-wave']+cmd
            result=subprocess.run(shell,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                                  universal_newlines=True,timeout=300)
            (out/(name+'.log')).write_text(result.stdout)
            if result.returncode or marker not in result.stdout or re.search(r'Fatal|Error-|TIMEOUT',result.stdout):
                raise SystemExit('Simulation failed: '+name)
            # Compare every observer transaction/count/benchmark event, including timestamps.
            events=[line for line in result.stdout.splitlines()
                    if line.startswith(('FINAL_','BENCH,','ARCH_','PASS '))]
            fingerprint=hashlib.sha256(('\n'.join(events)+'\n').encode()).hexdigest()
            fingerprints.append(fingerprint)
            report['runs'].append(dict(case=case,dumping=dump,status='PASS',
                                       events_sha256=fingerprint,command=cmd))
        if fingerprints[0]!=fingerprints[1]:raise SystemExit('Dumping changed observed behavior')
    report['status']='PASS';report['dump_on_off_equal']=True
    (out/'wave_summary.json').write_text(json.dumps(report,indent=2)+'\n')
    print('PASS checked workloads and dumping equivalence: '+a.variant)


if __name__=='__main__':main()

"""Collect measured results without exporting licensed tool transcripts or databases.

Fail on unmatched workloads, missing tests, unaccounted cancellations or differing
physical settings. Functional coverage holes remain explicit, never waived to hit 100%.
"""
import argparse
from collections import Counter
import gzip
import hashlib
import itertools
import json
import math
from pathlib import Path
import re

VARIANTS = ['baseline', 'p0', 'p3', 'p7']
NAMES = ['read_only', 'write_only', 'overlap_cross_slave', 'overlap_same_slave',
         'contended_mixed', 'pending_next_address', 'bounded_response_backpressure']


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def stats(values):
    if not values:
        return None
    values=sorted(values)
    return dict(count=len(values), mean=sum(values)/len(values), maximum=values[-1],
                p50=values[math.ceil(len(values)*.50)-1],
                p95=values[math.ceil(len(values)*.95)-1],
                p99=values[math.ceil(len(values)*.99)-1])


def functional(directory):
    summary=json.loads((directory/'summary.json').read_text())
    assert summary['status']=='PASS' and all(t['status']=='PASS' for t in summary['tests'])
    benchmark=(directory/'final_benchmark.log').read_text()
    workloads=[]
    for row in re.findall(r'^FINAL_BENCH,(.*)$',benchmark,re.M):
        mode,cycles,accepted,rb,wb,useful,completed=map(int,row.split(','))
        assert accepted==completed
        lat=[list(map(int,r.split(','))) for r in re.findall(r'^FINAL_LAT,(.*)$',benchmark,re.M)]
        lat=[r for r in lat if r[0]==mode]
        assert len(lat)==completed
        # Remove cycle timestamps, then compare each source's ordered intent stream.
        intent=[]
        for m in range(2):
            for d in range(2):
                stream=[]
                for r in re.findall(r'^FINAL_ACCEPT,(.*)$',benchmark,re.M):
                    ph,cy,mm,dd,ident,addr,beats=r.split(',')
                    if (int(ph),int(mm),int(dd))==(mode,m,d):
                        stream.append([int(ident),addr,int(beats)])
                intent.append(stream)
            stream=[]
            for r in re.findall(r'^FINAL_W,(.*)$',benchmark,re.M):
                ph,mm,data,mask=r.split(',')
                if (int(ph),int(mm))==(mode,m): stream.append([data,mask])
            intent.append(stream)
        digest=hashlib.sha256(json.dumps(intent,sort_keys=True).encode()).hexdigest()
        workloads.append(dict(name=NAMES[mode],cycles=cycles,transactions=accepted,
            read_beats=rb,write_beats=wb,effective_write_bytes=useful,
            beat_slot_bytes_per_cycle=16*(rb+wb)/cycles,
            effective_write_bytes_per_cycle=useful/cycles,
            effective_read_plus_write_bytes_per_cycle=(16*rb+useful)/cycles,
            workload_intent_sha256=digest,
            latency={direction:dict(offer_to_completion=stats([r[3] for r in lat if r[2]==d]),
                                   handshake_to_completion=stats([r[4] for r in lat if r[2]==d]))
                     for d,direction in enumerate(['write','read'])}))
    assert len(workloads)==7
    # Exact expected bins; a marker is printed only after byte-level checks pass.
    expected=set(itertools.product(range(2),range(2),range(4),[1,2],range(21)))
    hits=Counter(); holds=Counter(); capacity=Counter(); opposite=Counter(); reset=Counter(); events=Counter()
    counts=[]; errors=Counter(); boundaries=Counter()
    for seed in summary['seeds']:
        text=(directory/('final_seed_%d.log'%seed)).read_text()
        observed=Counter(tuple(map(int,r.split(','))) for r in re.findall(r'^FINAL_MATRIX,(.*)$',text,re.M))
        assert set(observed)==expected and all(v==1 for v in observed.values())
        hits.update(observed)
        for key,prefix in [(holds,'FINAL_HOLD'),(capacity,'FINAL_CAPACITY'),(opposite,'FINAL_OPPOSITE')]:
            for row in re.findall(r'^'+prefix+r',(.*)$',text,re.M):
                values=list(map(int,row.split(',')))
                key[tuple(values[:4] if prefix=='FINAL_HOLD' else values)]+=1
        # Error tasks check every returned beat/response before reaching PASS.
        # Classify the observed rejected addresses, not just the planned calls.
        for row in re.findall(r'^FINAL_ACCEPT,(.*)$',text,re.M):
            phase,cy,m,d,ident,addr,beats=row.split(',')
            addr=int(addr,16)
            if addr>=0x20000:
                errors[(int(m),int(d),'DECERR')]+=1
            elif addr%16:
                errors[(int(m),int(d),'SLVERR')]+=1
        boundaries.update(tuple(map(int,r.split(','))) for r in re.findall(r'^FINAL_BOUNDARY,(.*)$',text,re.M))
        reset.update(int(r) for r in re.findall(r'^FINAL_RESET,(\d+)$',text,re.M))
        events.update((name,int(port)) for name,port in re.findall(r'^FINAL_EVENT,([^,]+),(\d+)$',text,re.M))
        c=list(map(int,re.search(r'^FINAL_COUNTS,(.*)$',text,re.M).group(1).split(',')))
        assert c[0]==c[1]+c[2] and c[2]>0
        accepted_dir=Counter(int(r.split(',')[3]) for r in re.findall(r'^FINAL_ACCEPT,(.*)$',text,re.M))
        completed_dir=Counter(int(r.split(',')[2]) for r in re.findall(r'^FINAL_LAT,(.*)$',text,re.M))
        aborted_dir=Counter(int(r.split(',')[2]) for r in re.findall(r'^FINAL_ABORT,(.*)$',text,re.M))
        assert all(accepted_dir[d]==completed_dir[d]+aborted_dir[d] for d in range(2))
        counts.append(dict(seed=seed,accepted=c[0],completed=c[1],aborted=c[2],
            accepted_reads=accepted_dir[1],accepted_writes=accepted_dir[0],
            completed_reads=completed_dir[1],completed_writes=completed_dir[0],
            aborted_reads=aborted_dir[1],aborted_writes=aborted_dir[0],
            read_beats=c[3],write_beats=c[4],effective_write_bytes=c[5]))
    cov=dict(dependent_matrix=dict(legal_bins=len(expected),hit_bins=len(hits),miss_bins=[list(x) for x in sorted(expected-set(hits))],
        hits={','.join(map(str,k)):v for k,v in sorted(hits.items())}),
        held_response=[dict(bin=list(k),hits=v) for k,v in sorted(holds.items())],
        same_direction_capacity=[dict(bin=list(k),hits=v) for k,v in sorted(capacity.items())],
        opposite_direction=[dict(bin=list(k),hits=v) for k,v in sorted(opposite.items())],
        capture_completion_boundaries=[dict(bin=list(k),hits=v) for k,v in sorted(boundaries.items())],
        reset_phases=[dict(phase=p,hits=reset[p],status='HIT' if reset[p] else
            ('NOT_APPLICABLE_SHARED_CAPACITY' if p==6 and not summary['profile']&4 else 'UNCOVERED')) for p in range(7)],
        events=[dict(event=k[0],port=k[1],hits=v) for k,v in sorted(events.items())],
        rejected_address_response_bins=[dict(master=m,direction=d,response=resp,hits=errors[(m,d,resp)],
            status='HIT' if errors[(m,d,resp)] else 'UNCOVERED')
            for m in range(2) for d,resp in [(0,'DECERR'),(1,'SLVERR')]],
        exact_protocol_faults={fault:next((t['status'] for t in summary['tests'] if t['name']=='fault_'+fault),
            'NOT_APPLICABLE_SYNTHESIZED_ASSERTIONS') for fault in ['WID','WLAST','BID','RID','RLAST','BRESP','RRESP']},
        formal_proof=False)
    for event in ['stall_aw','stall_w','stall_b','stall_ar','stall_r','b_capture_and_complete',
                  'r_capture_and_complete','b_complete_pending_aw','r_complete_pending_ar','split']:
        cov.setdefault('event_matrix',[]).append(dict(event=event,hits=sum(v for (e,p),v in events.items() if e==event),
            status='HIT' if any(e==event for e,p in events) else
            ('NOT_APPLICABLE_SHARED_CAPACITY' if event=='split' and not summary['profile']&4 else 'UNCOVERED')))
    assert len(holds)==16 and len(capacity)==8 and len(opposite)==16
    assert len(boundaries)==(8 if summary['profile']&2 else 4)
    assert all(events[(event,p)]>0 for event in ['stall_aw','stall_w','stall_b','stall_ar','stall_r','b_capture_and_complete','r_capture_and_complete'] for p in range(2))
    return dict(status=summary['status'],checks=summary['tests'],seeds=summary['seeds'],
        source_commit=summary['source_commit'],profile=summary['profile'],baseline=summary['baseline'],
        source_sha256=summary['source_sha256'],workload_sha256=summary['final_workload_sha256'],
        frozen_testbench_sha256=summary['frozen_testbench_sha256'],
        generated_testbench_sha256=summary['generated_testbench_sha256'],runner_sha256=summary['runner_sha256'],
        counts=counts,coverage=cov,workloads=workloads,legacy_benchmark=summary['fixed_benchmark'],
        architecture_benchmark=summary['benchmark'],head_of_line=summary['head_of_line_benchmark'])


def physical(directory):
    manifest=json.loads((directory/'manifest.json').read_text())
    assert len(manifest['stages'])==2 and all(s['status']=='PASS' for s in manifest['stages'])
    reports={}
    for mode in ['setup','hold']:
        f=next((directory/'apr'/('timing_'+mode)).glob('*summary.gz'))
        reports[mode]=gzip.open(str(f),'rt').read()
    setup,hold=[float(re.search(r'WNS \(ns\):\|\s*([-.0-9]+)',reports[m]).group(1)) for m in ['setup','hold']]
    cap,tran=[int(re.search(r'\|\s*'+m+r'\s*\|\s*(\d+)',reports['setup']).group(1)) for m in ['max_cap','max_tran']]
    geometry='No DRC violations were found' in (directory/'apr/drc.rpt').read_text()
    connectivity='Found no problems or warnings.' in (directory/'apr/connectivity.rpt').read_text()
    area=re.search(r'(?m)^axi_interconnect_top\s+(\d+)\s+([.0-9]+)',(directory/'apr/area.rpt').read_text())
    net=(directory/'apr/routed.v').read_text()
    return dict(clock_ns=manifest['clock_ns'],configuration=manifest['configuration'],library_sha256=manifest['library_sha256'],
        flow_sha256=manifest['flow_sha256'],source_sha256=manifest['source_sha256'],
        routed_instances=int(area.group(1)),routed_cell_area_um2=float(area.group(2)),
        flip_flops=len(re.findall(r'(?m)^\s*DFF\w+\s',net)),setup_wns_ns=setup,hold_wns_ns=hold,
        max_cap_nets=cap,max_transition_nets=tran,geometry_drc_zero=geometry,connectivity_clean=connectivity,
        physical_checks='PASS' if setup>=0 and hold>=0 and cap==tran==0 and geometry and connectivity else 'FAIL',
        netlist_sha256=sha(directory/'apr/routed.v'),sdf_sha256=sha(directory/'apr/routed.sdf'))


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--runs',required=True);p.add_argument('--output',required=True)
    p.add_argument('--rtl-dir',default='rtl');p.add_argument('--gate-dir',default='gate')
    a=p.parse_args();root=Path(a.runs).resolve();out=Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False)
    rows=[]
    for v in VARIANTS:
        rtl=root/a.rtl_dir/v
        gate=root/a.gate_dir/v
        ppa=root/'ppa'/v
        if v=='baseline' and not (ppa/'apr').exists(): ppa=root/'ppa/baseline_retry'
        f=functional(rtl);g=functional(gate);phys=physical(ppa)
        assert f['source_sha256']==g['source_sha256']
        assert all(phys['source_sha256'][n]==h for n,h in f['source_sha256'].items())
        for x,y in zip(f['workloads'],g['workloads']):
            assert all(x[k]==y[k] for k in ['name','cycles','transactions','read_beats','write_beats','effective_write_bytes','workload_intent_sha256'])
        rows.append(dict(variant=v,rtl=f,gate=g,physical=phys))
    for row in rows:
        phys=row['physical'];ref=rows[0]['physical']
        assert all(phys[k]==ref[k] for k in ['configuration','library_sha256','flow_sha256','clock_ns'])
        assert row['rtl']['workload_sha256']==rows[0]['rtl']['workload_sha256']
        for i,b in enumerate(row['rtl']['workloads']):
            baseline=rows[0]['rtl']['workloads'][i];a0=rows[1]['rtl']['workloads'][i]
            assert all(b[k]==baseline[k] for k in ['name','transactions','read_beats','write_beats','effective_write_bytes','workload_intent_sha256'])
            b['throughput_gain_vs_original_baseline_percent']=100*(baseline['cycles']/b['cycles']-1)
            b['throughput_gain_vs_A_profile0_percent']=100*(a0['cycles']/b['cycles']-1)
    (out/'comparison.json').write_text(json.dumps(rows,indent=2)+'\n')
    (out/'README.md').write_text('Measured final validation summaries. Raw logs, actual commands, return codes and licensed tool products remain in the local evidence directory. No formal proof or SDF timing simulation is implied.\n')
    print('PASS: four RTL/gate variants, identical workload intent and physical settings')
    for row in rows:
        print(row['variant'],row['physical']['physical_checks'],row['physical']['routed_cell_area_um2'],len(row['rtl']['checks']))


if __name__=='__main__':
    main()

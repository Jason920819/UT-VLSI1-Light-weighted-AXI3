"""Collect measured results without exporting licensed tool transcripts or databases.

Fail on unmatched workloads, missing tests, unaccounted cancellations or differing
physical settings. Functional coverage holes remain explicit, never waived to hit 100%.
"""
import argparse
from collections import Counter, defaultdict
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


def schedule_digest(text, seed, phases):
    """Check observed cycle-relative availability against the stateless contract."""
    mask=(1<<32)-1
    observed=[(int(p),int(c),int(bits,16)) for p,c,bits in
              re.findall(r'^FINAL_SCHEDULE,(\d+),(\d+),([0-9a-fA-F]+)$',text,re.M)]
    assert len(observed)==64*len(phases)
    assert {(p,c) for p,c,b in observed}=={(p,c) for p in phases for c in range(1,65)}
    for phase,cycle,bits in observed:
        expected=0
        for slave in range(2):
            for ch in range(4):
                x=(seed ^ (cycle*0x9e3779b9) ^ ((slave+1)*0x85ebca6b) ^ ((ch+1)*0xc2b2ae35))&mask
                x^=(x<<13)&mask; x^=x>>17; x^=(x<<5)&mask
                if (cycle+ch+slave)%4==3 or x%4!=0: expected|=1<<(slave*4+ch)
        assert bits==expected,(phase,cycle,bits,expected)
    return hashlib.sha256(json.dumps(sorted(observed)).encode()).hexdigest()


def functional(directory):
    summary=json.loads((directory/'summary.json').read_text())
    assert summary['status']=='PASS' and all(t['status']=='PASS' for t in summary['tests'])
    code_coverage=dict(status='NOT_COLLECTED',scope='RTL primary DUT only; positive ARCH/FINAL tests and benchmarks')
    if summary.get('coverage_requested'):
        dashboard=(directory/'coverage/dashboard.txt').read_text()
        block=dashboard.split('Total Coverage Summary',1)[1]
        match=re.search(r'SCORE\s+LINE\s+COND\s+TOGGLE\s+FSM\s+BRANCH\s+ASSERT\s*\n\s*([^\n]+)',block)
        assert match, 'Missing measured URG summary'
        values=match.group(1).split()
        assert len(values)==7
        code_coverage.update(status='MEASURED',percent={name:None if value=='--' else float(value)
            for name,value in zip(['score','line','condition','toggle','fsm','branch','assertion'],values)})
    benchmark=(directory/'final_benchmark.log').read_text()
    assert not re.search(r'^FINAL_(ABORT|CANCELLED_OFFER),',benchmark,re.M), 'Performance workloads cannot hide reset losses'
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
    benchmark_schedule=schedule_digest(benchmark,1,[6])
    # Exact expected bins; a marker is printed only after byte-level checks pass.
    expected=set(itertools.product(range(2),range(2),range(4),[1,2],range(21)))
    hits=Counter(); holds=Counter(); capacity=Counter(); opposite=Counter(); reset=Counter(); events=Counter()
    counts=[]; errors=Counter(); boundaries=Counter()
    error_holds=Counter(); early_resets=Counter(); pending_resets=Counter(); same_edge=Counter()
    schedule_hashes={}; stress_offer=[]; stress_accepted=[]; unbounded_hits=0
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
        error_holds.update(tuple(map(int,r.split(','))) for r in re.findall(r'^AUDIT_ERROR_HOLD,(.*)$',text,re.M))
        early_resets.update(tuple(map(int,r.split(','))) for r in re.findall(r'^AUDIT_EARLY_RESET,(.*)$',text,re.M))
        pending_resets.update(int(r) for r in re.findall(r'^AUDIT_PENDING_RESET,(\d+)$',text,re.M))
        unbounded_hits+=len(re.findall(r'^AUDIT_UNBOUNDED_ENDPOINT,600$',text,re.M))
        schedule_hashes[str(seed)]=schedule_digest(text,seed,[200,201])
        grouped=defaultdict(set)
        for r in re.findall(r'^FINAL_ACCEPT,(.*)$',text,re.M):
            phase,cy,m,d,ident,addr,beats=r.split(',')
            grouped[(int(phase),int(cy),int(m))].add(int(d))
        for (phase,cy,m),directions in grouped.items():
            if directions=={0,1}:same_edge[m]+=1
        for r in re.findall(r'^FINAL_LAT,(.*)$',text,re.M):
            phase,m,d,offer,accepted=map(int,r.split(','))
            if phase in [200,201]:stress_offer.append(offer);stress_accepted.append(accepted)
        c=list(map(int,re.search(r'^FINAL_COUNTS,(.*)$',text,re.M).group(1).split(',')))
        assert c[0]==c[1]+c[2] and c[2]>0
        accepted_dir=Counter(int(r.split(',')[3]) for r in re.findall(r'^FINAL_ACCEPT,(.*)$',text,re.M))
        completed_dir=Counter(int(r.split(',')[2]) for r in re.findall(r'^FINAL_LAT,(.*)$',text,re.M))
        aborted_dir=Counter(int(r.split(',')[2]) for r in re.findall(r'^FINAL_ABORT,(.*)$',text,re.M))
        assert all(accepted_dir[d]==completed_dir[d]+aborted_dir[d] for d in range(2))
        lanes=[]
        for r in re.findall(r'^FINAL_LANE_COUNTS,(.*)$',text,re.M):
            m,d,acc,done,abort,cancel=map(int,r.split(','))
            a=sum(tuple(map(int,x.split(',')[2:4]))==(m,d) for x in re.findall(r'^FINAL_ACCEPT,(.*)$',text,re.M))
            completed=sum(tuple(map(int,x.split(',')[1:3]))==(m,d) for x in re.findall(r'^FINAL_LAT,(.*)$',text,re.M))
            aborted=sum(tuple(map(int,x.split(',')[1:3]))==(m,d) for x in re.findall(r'^FINAL_ABORT,(.*)$',text,re.M))
            cancelled=sum(tuple(map(int,x.split(',')[1:3]))==(m,d) for x in re.findall(r'^FINAL_CANCELLED_OFFER,(.*)$',text,re.M))
            assert (acc,done,abort,cancel)==(a,completed,aborted,cancelled) and acc==done+abort
            lanes.append(dict(master=m,direction=d,accepted=acc,completed=done,aborted=abort,cancelled_unaccepted_offers=cancel))
        assert len(lanes)==4
        counts.append(dict(seed=seed,accepted=c[0],completed=c[1],aborted=c[2],
            accepted_reads=accepted_dir[1],accepted_writes=accepted_dir[0],
            completed_reads=completed_dir[1],completed_writes=completed_dir[0],
            aborted_reads=aborted_dir[1],aborted_writes=aborted_dir[0],
            read_beats=c[3],write_beats=c[4],effective_write_bytes=c[5],lanes=lanes))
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
    def matrix(counter, expected, applicable=True, reason=''):
        return [dict(bin=list(k) if isinstance(k,tuple) else k,hits=counter[k],
                     status=('HIT' if counter[k] else 'UNCOVERED') if applicable else 'NOT_APPLICABLE',
                     applicability_reason=reason) for k in sorted(expected)]
    tuples=set(itertools.product(range(2),range(2),range(2)))
    cov['held_error_with_normal_opposite']=matrix(error_holds,tuples)
    cov['reset_after_proven_early_release']=matrix(early_resets,tuples,bool(summary['profile']&2),
        '' if summary['profile']&2 else 'Reference ownership cannot move to the contender before the held upstream response completes')
    cov['reset_with_unaccepted_next_offer']=matrix(pending_resets,{0,1})
    cov['simultaneous_aw_ar_accept']=matrix(same_edge,{0,1},bool(summary['profile']&4),
        '' if summary['profile']&4 else 'The one-total-outstanding contract forbids simultaneous acceptance')
    cov['unbounded_endpoint_assumption_check']=dict(hits=unbounded_hits,blocked_cycles=600,
        bounded_fairness_applied=False,status='HIT' if unbounded_hits else 'UNCOVERED')
    controls_text=(directory/('tb_axi_controls.log' if summary['baseline'] else 'tb_arch_controls.log')).read_text()
    controls=Counter(re.findall(r'^FINAL_CONTROL,([^\s]+)$',controls_text,re.M))
    if summary['baseline']:
        assert 'PASS controls:' in controls_text
        cov['control_cases']=[dict(case='unchanged_baseline_control_suite',hits=1,status='DIRECTED_PASS')]
    else:
        required={'sticky_owner','stale_owner_rejected','reset_no_owner',
                  'direct_other_handoff' if summary['profile']&1 else 'release_idle_gap',
                  'split_independent_lanes' if summary['profile']&4 else
                  ('completion_direction_rotation' if summary['profile']&1 else 'idle_direction_rotation')}
        assert all(controls[k]>0 for k in required)
        cov['control_cases']=[dict(case=k,hits=controls[k],status='HIT') for k in sorted(required)]
    cov['bounded_progress']=dict(condition='Independent downstream gates stall at most 3 cycles; source W gaps at most 3, B/R response holds at most 4',
        asserted_bound_cycles=512,observed_offer_latency=stats(stress_offer),observed_accepted_latency=stats(stress_accepted),
        maximum_conditionally_checked=True)
    cov['remaining_unproven']=['No formal proof or exhaustive relative-stall-schedule exploration',
        'No exhaustive internal FSM cross; no missing internal cross is classified as proven unreachable']
    for event in ['stall_aw','stall_w','stall_b','stall_ar','stall_r','b_capture_and_complete',
                  'r_capture_and_complete','b_complete_pending_aw','r_complete_pending_ar','split']:
        cov.setdefault('event_matrix',[]).append(dict(event=event,hits=sum(v for (e,p),v in events.items() if e==event),
            status='HIT' if any(e==event for e,p in events) else
            ('NOT_APPLICABLE_SHARED_CAPACITY' if event=='split' and not summary['profile']&4 else 'UNCOVERED')))
    assert set(holds)==set(itertools.product(range(2),range(2),range(2),[1,2]))
    assert set(capacity)==tuples and set(opposite)==set(itertools.product(range(2),range(2),range(2),range(2)))
    assert set(boundaries)==set(itertools.product(range(2),range(2),range(2) if summary['profile']&2 else [0]))
    assert set(error_holds)==tuples and set(pending_resets)=={0,1} and unbounded_hits==len(summary['seeds'])
    assert set(early_resets)==(tuples if summary['profile']&2 else set())
    assert (all(same_edge[m]>0 for m in range(2)) if summary['profile']&4 else not same_edge)
    assert stress_offer and max(stress_offer)<=512 and max(stress_accepted)<=512
    assert all(events[(event,p)]>0 for event in ['stall_aw','stall_w','stall_b','stall_ar','stall_r','b_capture_and_complete','r_capture_and_complete'] for p in range(2))
    return dict(status=summary['status'],checks=summary['tests'],seeds=summary['seeds'],
        source_commit=summary['source_commit'],profile=summary['profile'],baseline=summary['baseline'],
        verification_commit=summary['checkout_commit'],code_coverage=code_coverage,
        source_sha256=summary['source_sha256'],workload_sha256=summary['final_workload_sha256'],
        frozen_testbench_sha256=summary['frozen_testbench_sha256'],
        common_driver_sha256=summary['supplementary_sha256'],
        generated_testbench_sha256=summary['generated_testbench_sha256'],runner_sha256=summary['runner_sha256'],
        netlist_sha256=summary.get('netlist_sha256'),
        stall_schedule_sha256=schedule_hashes,benchmark_stall_schedule_sha256=benchmark_schedule,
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
        assert g['netlist_sha256']==phys['netlist_sha256'], 'Gate run must use this run\'s routed netlist'
        assert f['stall_schedule_sha256']==g['stall_schedule_sha256']
        assert f['benchmark_stall_schedule_sha256']==g['benchmark_stall_schedule_sha256']
        assert f['counts']==g['counts'], 'RTL/gate ledgers differ'
        # Simulation-only DUT protocol assertions are absent from synthesized
        # gates. Compare every positive bin exactly, and check the negative-test
        # scope explicitly rather than counting absent assertions as gate passes.
        assert {k:v for k,v in f['coverage'].items() if k!='exact_protocol_faults'}=={
            k:v for k,v in g['coverage'].items() if k!='exact_protocol_faults'}, 'RTL/gate positive bins differ'
        assert all(v=='PASS' for v in f['coverage']['exact_protocol_faults'].values())
        assert all(v=='NOT_APPLICABLE_SYNTHESIZED_ASSERTIONS' for v in g['coverage']['exact_protocol_faults'].values())
        assert all(phys['source_sha256'][n]==h for n,h in f['source_sha256'].items())
        assert len(f['workloads'])==len(g['workloads'])
        for x,y in zip(f['workloads'],g['workloads']):
            assert all(x[k]==y[k] for k in ['name','cycles','transactions','read_beats','write_beats','effective_write_bytes','workload_intent_sha256','latency'])
        rows.append(dict(variant=v,rtl=f,gate=g,physical=phys))
    for row in rows:
        phys=row['physical'];ref=rows[0]['physical']
        assert all(phys[k]==ref[k] for k in ['configuration','library_sha256','flow_sha256','clock_ns'])
        assert row['rtl']['workload_sha256']==rows[0]['rtl']['workload_sha256']
        assert row['rtl']['common_driver_sha256']==rows[0]['rtl']['common_driver_sha256']
        assert row['rtl']['stall_schedule_sha256']==rows[0]['rtl']['stall_schedule_sha256']
        assert row['rtl']['benchmark_stall_schedule_sha256']==rows[0]['rtl']['benchmark_stall_schedule_sha256']
        for i,b in enumerate(row['rtl']['workloads']):
            baseline=rows[0]['rtl']['workloads'][i];a0=rows[1]['rtl']['workloads'][i]
            assert all(b[k]==baseline[k] for k in ['name','transactions','read_beats','write_beats','effective_write_bytes','workload_intent_sha256'])
            b['throughput_gain_vs_original_baseline_percent']=100*(baseline['cycles']/b['cycles']-1)
            b['throughput_gain_vs_A_profile0_percent']=100*(a0['cycles']/b['cycles']-1)
    (out/'comparison.json').write_text(json.dumps(rows,indent=2)+'\n')
    status='PASS' if all(r['physical']['physical_checks']=='PASS' for r in rows) else 'FAIL_PHYSICAL'
    config={k:rows[0]['physical'][k] for k in ['configuration','library_sha256','flow_sha256','clock_ns']}
    (out/'comparison_status.json').write_text(json.dumps(dict(status=status,
        physical_config_sha256=hashlib.sha256(json.dumps(config,sort_keys=True).encode()).hexdigest(),
        schedule_policy='Per-case reset-relative downstream availability; transaction-keyed source delays',
        original_baseline_distinct_from_profile0=True,successful_beats=[1,2],formal_proof=False),indent=2)+'\n')
    (out/'README.md').write_text('Measured final validation summaries. Raw logs, actual commands, return codes and licensed tool products remain in the local evidence directory. No formal proof or SDF timing simulation is implied.\n')
    print(status+': four RTL/gate variants, identical workload intent, stall schedules and physical settings')
    for row in rows:
        print(row['variant'],row['physical']['physical_checks'],row['physical']['routed_cell_area_um2'],len(row['rtl']['checks']))
    if status!='PASS': raise SystemExit(1)


if __name__=='__main__':
    main()

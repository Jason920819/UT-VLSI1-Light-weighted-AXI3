"""Render actual observation VCD windows and export small portable traces.

Requires matplotlib. No signal values are invented or stimulus modified.
"""
import argparse
from variant import CHOICES, DISPLAY_NAMES, resolve
import bisect
import hashlib
import json
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt


def read_vcd(path):
    names={};widths={};traces={};time=0;header=[];body=False
    for line in path.read_text().splitlines():
        s=line.strip()
        if not body:
            header.append(line)
            if s.startswith('$var'):
                f=s.split();names[f[4]]=f[3];widths[f[3]]=int(f[2]);traces[f[3]]=[]
            if s.startswith('$enddefinitions'):body=True
            continue
        if s.startswith('#'):time=int(s[1:])
        elif s and s[0]in '01xXzZ':
            code=s[1:]
            if code in traces:traces[code].append((time,s[0].lower()))
        elif s.startswith(('b','B')):
            val,code=s[1:].split()
            if code in traces:traces[code].append((time,val.lower()))
    return names,widths,traces


def at(trace,t):
    i=bisect.bisect_right(trace,(t,chr(127)))-1
    return trace[i][1]if i>=0 else 'x'


def number(val):
    return None if any(c in val for c in 'xz')else int(val,2)


def export(vcd,out,case,start,end,title):
    names,widths,traces=read_vcd(vcd)
    # Authored header omits simulator/host banners while preserving every sampled value.
    header=['$comment Actual VCD window; original start %d ps; %s $end'%(start,case),
            '$timescale 1ps $end','$scope module axi3_wave_probe $end']
    for name,code in names.items():header.append('$var wire %d %s %s $end'%(widths[code],code,name))
    header+=['$upscope $end','$enddefinitions $end','#0','$dumpvars']
    def change(code,val):return val+code if widths[code]==1 else 'b'+val+' '+code
    header += [change(c,at(t,start))for c,t in traces.items()]+['$end']
    events=sorted((t-start,c,v)for c,trace in traces.items()for t,v in trace if start<t<=end)
    previous=0
    for t,c,v in events:
        if t!=previous:header.append('#'+str(t));previous=t
        header.append(change(c,v))
    header.append('#'+str(end-start))
    (out/(case+'.vcd')).write_text('\n'.join(header)+'\n')
    fields=['clk','rst_n','m0_awvalid','m0_awready','m0_aw_addr','m0_aw_id','m0_aw_len',
            'm0_wvalid','m0_wready','m0_w_data','m0_w_strb','m0_w_last',
            'm0_bvalid','m0_bready','m0_b_id','m0_b_resp',
            'm0_arvalid','m0_arready','m0_ar_addr','m0_ar_id','m0_ar_len',
            'm0_rvalid','m0_rready','m0_r_data','m0_r_id','m0_r_resp','m0_r_last',
            'm1_awvalid','m1_awready','m1_wvalid','m1_wready','m1_bvalid','m1_bready',
            'm1_arvalid','m1_arready','m1_rvalid','m1_rready',
            'read_has_q','write_has_q','read_rfull_q','write_bfull_q',
            'read_owner','read_owned','write_owner','write_owned']
    fig,ax=plt.subplots(figsize=(17,15));fig.patch.set_facecolor('white')
    for i,name in enumerate(fields):
        code=names[name];trace=traces[code];y=len(fields)-i
        values=[(start,at(trace,start))]+[(t,v)for t,v in trace if start<t<end]+[(end,at(trace,end))]
        color='#147a55'if not name.startswith('m1')else '#235ca1'
        ax.axhline(y,color='#e8edf1',lw=.6)
        if widths[code]==1:
            x=[(t-start)/1000 for t,v in values];h=[y+.6*(number(v)or 0)for t,v in values]
            ax.step(x,h,where='post',color=color,lw=1)
        else:
            for (t,v),(t2,_)in zip(values,values[1:]):
                a=(t-start)/1000;b=(t2-start)/1000
                ax.plot([a,b],[y+.12,y+.12],color=color,lw=.7)
                ax.plot([a,b],[y+.62,y+.62],color=color,lw=.7)
                n=number(v);label=v if n is None else format(n & 0xffff if widths[code]>32 else n,'x')
                if b-a>=10:ax.text((a+b)/2,y+.3,label,ha='center',va='center',fontsize=6.5,clip_on=True)
        label=name+(' [low16,hex]'if widths[code]>32 else ' [hex]'if widths[code]>1 else '')
        ax.text(-4,y+.28,label,ha='right',va='center',fontsize=7)
    # Mark true sampled handshakes (pre-edge VALID/READY) in their VALID rows.
    edges=[t for t,v in traces[names['clk']]if v=='1'and start<=t<=end]
    handshakes={};stalls={}
    for m in range(2):
        for ch in ['aw','w','b','ar','r']:
            valid='m%d_%svalid'%(m,ch);ready='m%d_%sready'%(m,ch)
            hs=[t for t in edges if at(traces[names[valid]],t-1)=='1'and at(traces[names[ready]],t-1)=='1']
            stall=[t for t in edges if at(traces[names[valid]],t-1)=='1'and at(traces[names[ready]],t-1)=='0']
            handshakes[valid]=len(hs);stalls[valid]=len(stall)
            if valid in fields:
                y=len(fields)-fields.index(valid)
                ax.scatter([(t-start)/1000 for t in hs],[y+.85]*len(hs),s=9,c='#159d5e',zorder=4)
                ax.scatter([(t-start)/1000 for t in stall],[y+.85]*len(stall),s=10,c='#df9400',marker='x',zorder=4)
    ax.set_xlim(0,(end-start)/1000);ax.set_ylim(.5,len(fields)+1.5);ax.set_yticks([])
    ax.set_xlabel('Time relative to window start (ns); green dot = sampled handshake, amber x = stalled VALID')
    ax.set_title(title+'\nActual RTL simulation, seed 1; data rows show low 16 bits, VCD retains full 128 bits',fontsize=12)
    ax.grid(axis='x',alpha=.2);fig.subplots_adjust(left=.18,right=.99,top=.95,bottom=.045)
    fig.savefig(out/(case+'.png'),dpi=130);plt.close(fig)
    viewer='[timestart] 0\n'
    viewer+='\n'.join('axi3_wave_probe.'+f for f in fields)+'\n'
    (out/(case+'.gtkw')).write_text(viewer)
    return dict(case=case,original_start_ps=start,original_end_ps=end,
                handshakes=handshakes,stall_samples=stalls,
                vcd_sha256=hashlib.sha256((out/(case+'.vcd')).read_bytes()).hexdigest(),
                png_sha256=hashlib.sha256((out/(case+'.png')).read_bytes()).hexdigest())


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--input',required=True)
    p.add_argument('--output',required=True);p.add_argument('--variant',required=True,choices=CHOICES)
    a=p.parse_args();a.variant=resolve(a.variant)
    label=DISPLAY_NAMES[a.variant]
    src=Path(a.input);out=Path(a.output);out.mkdir(parents=True,exist_ok=False)
    n,w,t=read_vcd(src/'fixed.vcd')
    first=next(ts for ts,v in t[n['m0_aw_len']]if number(v)==1)
    cases=[export(src/'fixed.vcd',out,'normal_2beat',max(0,first-40000),first+360000,label+': normal two-beat write then read')]
    n,w,t=read_vcd(src/'common.vcd')
    for name,phase,span,title in [('parallel_rw',3,410000,'same-master independent write/read offers'),
                                  ('contention',4,460000,'two masters contending for slave 0'),
                                  ('backpressure',6,610000,'bounded independent response backpressure')]:
        begin=next(ts for ts,v in t[n['phase']]if number(v)==phase)
        cases.append(export(src/'common.vcd',out,name,max(0,begin-20000),begin+span,label+': '+title))
    assert cases[0]['handshakes']['m0_wvalid']>=2 and cases[0]['handshakes']['m0_rvalid']>=2
    assert cases[2]['handshakes']['m0_awvalid'] and cases[2]['handshakes']['m1_awvalid']
    assert cases[3]['stall_samples']['m0_bvalid'] or cases[3]['stall_samples']['m0_rvalid']
    simultaneous=any(number(at(t[n['read_has_q']],ts))==1 and number(at(t[n['write_has_q']],ts))==1
                     for ts,v in t[n['clk']]if v=='1'and number(at(t[n['phase']],ts))==3)
    assert simultaneous==(a.variant=='final_profile7'),'Unexpected read/write admission contract'
    (out/'windows.json').write_text(json.dumps(dict(cases=cases,simultaneous_m0_rw=simultaneous),indent=2)+'\n')


if __name__=='__main__':main()

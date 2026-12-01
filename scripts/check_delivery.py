"""Check delivery selection, artifact hashes, image headers and navigation links."""
import hashlib
import json
from pathlib import Path
import re
import struct
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]
RUN = ROOT/'results/repository_delivery/run_2026-11-30'


def check():
    protected=json.loads((RUN/'protected_hashes_before.json').read_text())
    for name,expected in protected.items():
        assert hashlib.sha256((ROOT/name).read_bytes()).hexdigest()==expected, name
    variants=['baseline','address_opt','fast_early','final_profile7']
    for name,profile in zip(variants,[0,0,3,7]):
        m=json.loads((ROOT/'configs/variants'/(name+'.json')).read_text())
        assert m['profile']==profile and m['compile_defines']==['AXI3_ARCH_PROFILE='+str(profile)]
        assert m['selected_final']==(name=='final_profile7')
        assert m['successful_burst_beats']==[1,2]
        assert m['source_commit']==('327a5736187d0206e9cf7e5b874063c2ce95fd91'if name=='baseline'else '3a90aea52bf7bd52c296196f7f0b350dada4011f')
        assert m['file_list']=='rtl/files.f' and len(m['file_list_sha256'])==64
        simulation=ROOT/'artifacts/simulation'/name/'run_2026-11-30'
        summary=json.loads((simulation/'run_manifest.json').read_text())
        assert summary['status']=='PASS'and summary['dump_on_off_equal']
        assert summary['source_commit']==m['source_commit']and summary['profile']==profile
        for case in ['normal_2beat','contention','backpressure','parallel_rw']:
            text=(simulation/(case+'.vcd')).read_text()
            assert '$timescale 1ps $end'in text and '$enddefinitions $end'in text
            assert re.search(r'\$var wire 128 \S+ m0_w_data',text)
            assert (simulation/(case+'.gtkw')).stat().st_size>0
        layout=json.loads((ROOT/'artifacts/layout'/name/'run_2026-11-30/manifest.json').read_text())
        assert layout['source_commit']==m['source_commit'] and layout['new_apr_run']is False
        assert layout['clock_ns']==6 and layout['stage']=='post-route'
    manifest=json.loads((RUN/'artifact_manifest.json').read_text())
    for name,item in manifest['artifacts'].items():
        p=ROOT/name;raw=p.read_bytes()
        assert len(raw)==item['bytes']and hashlib.sha256(raw).hexdigest()==item['sha256'],name
        assert len(raw)<5*1024*1024,'Unexpected large curated artifact: '+name
        if p.suffix=='.png':
            assert raw[:8]==b'\x89PNG\r\n\x1a\n'
            width,height=struct.unpack('>II',raw[16:24]);assert width>=640 and height>=480
    docs=[ROOT/'README.md',ROOT/'results/README.md']
    docs += [ROOT/'docs'/n for n in ['design_versions.md','project_overview.md','repository_guide.md','final_comparison.md','evidence_guide.md']]
    docs += list((ROOT/'artifacts').rglob('*.md'))
    checked=0
    for p in docs:
        for target in re.findall(r'!?\[[^\]]*\]\(([^\s)]+)\)',p.read_text()):
            if target.startswith(('https://','http://','#')):continue
            dest=(p.parent/unquote(target.split('#')[0])).resolve()
            assert dest.exists(),'Broken link: '+str(p.relative_to(ROOT))+' -> '+target
            checked+=1
    print('PASS four variant contracts, protected inputs, artifact hashes/headers and %d navigation links'%checked)


if __name__=='__main__':check()

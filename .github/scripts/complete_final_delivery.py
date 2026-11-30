"""Complete only the explicitly authorized final integration PR after CI passes.

Uses the normal merge API; never writes refs, changes settings or deletes branches.
The fixed PR/repository/branch guards make this job inert for future proposals.
"""
import argparse
import json
import os
from pathlib import Path
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
CONFIG = json.loads((ROOT/'.github/final_delivery.json').read_text())


def check_config():
    assert CONFIG['repository']=='Jason920819/UT-VLSI1-Light-weighted-AXI3'
    assert CONFIG['pull_request']==12 and CONFIG['integration_branch']=='integration/final-delivery'
    assert [p['number'] for p in CONFIG['stack']]==[6,8,9,10,11]
    assert [p['number'] for p in CONFIG['close_without_merge']]==[3,7]
    assert CONFIG['preserved_pr']['number']==2
    assert 'Optimization-attempts' in {b['name']for b in CONFIG['preserved_branches']}
    assert 'main' not in {b['name']for b in CONFIG['preserved_branches']}


def api(method, endpoint, payload=None):
    assert (endpoint=='' or endpoint.startswith('/')) and '://' not in endpoint
    data=None if payload is None else json.dumps(payload).encode()
    req=urllib.request.Request('https://api.github.com/repos/'+CONFIG['repository']+endpoint,
        data=data,method=method,headers={
            'Authorization':'Bearer '+os.environ['GH_TOKEN'],
            'Accept':'application/vnd.github+json','Content-Type':'application/json',
            'X-GitHub-Api-Version':'2022-11-28'})
    try:
        with urllib.request.urlopen(req,timeout=60)as response:
            body=response.read()
            return json.loads(body)if body else None
    except urllib.error.HTTPError as error:
        # Do not log authentication headers or credentials.
        raise RuntimeError('GitHub API %s %s returned HTTP %d'%(method,endpoint,error.code))from None


def protected_refs():
    branches=api('GET','/branches?per_page=100')
    actual={b['name']:b['commit']['sha']for b in branches}
    for item in CONFIG['preserved_branches']:
        assert actual.get(item['name'])==item['sha'],'Protected branch changed: '+item['name']
    tag=api('GET','/git/ref/tags/baseline-v1.0.0')
    assert tag['object']['sha']==CONFIG['baseline_tag_object'],'Baseline tag changed'
    resolved=api('GET','/git/tags/'+CONFIG['baseline_tag_object'])
    assert resolved['object']['sha']==CONFIG['baseline_resolved_commit']
    teammate=api('GET','/pulls/2')
    assert teammate['state']==CONFIG['preserved_pr']['state']
    assert teammate['head']['sha']==CONFIG['preserved_pr']['head']
    return actual


def contained(commit, main):
    comparison=api('GET','/compare/'+commit+'...'+main)
    return comparison['status']in ['ahead','identical']


def execute():
    assert os.environ.get('GITHUB_REPOSITORY')==CONFIG['repository']
    assert os.environ.get('GITHUB_EVENT_NAME')=='pull_request'
    event=json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())
    assert event['number']==CONFIG['pull_request']
    assert event['pull_request']['head']['repo']['full_name']==CONFIG['repository']
    expected_head=os.environ['EXPECTED_HEAD']
    assert expected_head==event['pull_request']['head']['sha']
    assert os.environ.get('VERIFICATION_RESULT')=='success'
    pr=api('GET','/pulls/12')
    assert pr['base']['ref']=='main'and pr['head']['ref']==CONFIG['integration_branch']
    assert pr['head']['sha']==expected_head,'PR head changed after tested commit'
    assert not pr['draft']
    refs=protected_refs()
    assert contained(CONFIG['approved_delivery'],expected_head),'Approved delivery ancestry missing'
    # Preserve original workload/RTL/flow/dated results and published artifacts.
    changed=api('GET','/compare/'+CONFIG['approved_delivery']+'...'+expected_head)
    assert len(changed['files'])<300
    for f in changed['files']:
        assert not f['filename'].startswith(('rtl/','tb/','flow/','results/','artifacts/','configs/'))
    for item in CONFIG['stack']+CONFIG['close_without_merge']:
        old=api('GET','/pulls/'+str(item['number']))
        assert old['head']['sha']==item['head'],'Historical PR head changed'
    repository=api('GET','')
    assert repository['default_branch']=='main'
    assert not repository['delete_branch_on_merge'],'Automatic branch deletion is enabled; stopping'
    if not pr['merged']:
        assert pr['state']=='open'
        assert refs['main']==CONFIG['expected_main'],'Main advanced; review required before merge'
        result=api('PUT','/pulls/12/merge',dict(sha=expected_head,merge_method='merge',
            commit_title='Merge pull request #12: verified four-variant final delivery',
            commit_message='Owner-authorized integration of #6, #8, #9, #10 and #11. Preserve all branches and baseline tag; independent teammate experiments are excluded.'))
        assert result['merged'],result.get('message','Merge did not complete')
        merge_sha=result['sha']
    else:
        # Safe reruns can finish cleanup after an already completed integration.
        merge_sha=pr['merge_commit_sha']
    merged=api('GET','/git/commits/'+merge_sha)
    head=api('GET','/git/commits/'+expected_head)
    assert merged['tree']['sha']==head['tree']['sha'],'Main tree differs from tested delivery'
    current=api('GET','/git/ref/heads/main')['object']['sha']
    assert contained(merge_sha,current)
    cleaned=[]
    for item in CONFIG['stack']:
        number=item['number'];old=api('GET','/pulls/'+str(number))
        assert old['head']['sha']==item['head']
        assert contained(item['head'],current),'Included PR is not in main'
        if old['state']=='open':
            api('POST','/issues/'+str(number)+'/comments',dict(body=
                'Included in main by consolidated final-delivery PR #12. Its exact head is an ancestor of main. Closing this superseded stacked proposal; the original branch and all commits are retained. SDF/coverage limitations remain documented.'))
            api('PATCH','/pulls/'+str(number),dict(state='closed'))
        cleaned.append(dict(number=number,disposition='included in main',merged=old['merged']))
    for item in CONFIG['close_without_merge']:
        number=item['number'];old=api('GET','/pulls/'+str(number))
        assert old['head']['sha']==item['head']
        if old['state']=='open':
            api('POST','/issues/'+str(number)+'/comments',dict(body=item['reason']))
            api('PATCH','/pulls/'+str(number),dict(state='closed'))
        cleaned.append(dict(number=number,disposition='closed without merging; branch retained'))
    after=protected_refs()
    result=dict(status='PASS',pull_request=12,tested_head=expected_head,
        merge_commit=merge_sha,tree_sha=head['tree']['sha'],cleaned=cleaned,
        preserved_branches={b['name']:after[b['name']]for b in CONFIG['preserved_branches']},
        baseline_tag=CONFIG['baseline_tag_object'],teammate_pr_unchanged=2)
    dest=ROOT/'build/integration_result.json';dest.parent.mkdir(exist_ok=True)
    dest.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result,indent=2))


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check-config',action='store_true')
    args=parser.parse_args();check_config()
    if args.check_config:print('PASS fixed integration scope and preservation configuration; no API writes')
    else:execute()

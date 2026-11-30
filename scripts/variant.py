"""Select an immutable source and explicit profile; never infer baseline from p0."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
NAMES = ['baseline', 'address_opt', 'fast_early', 'final_profile7']


def load(name):
    m = json.loads((ROOT/'configs/variants'/(name+'.json')).read_text())
    if m['name'] != name or m['compile_defines'] != ['AXI3_ARCH_PROFILE='+str(m['profile'])]:
        raise SystemExit('Variant/profile definition mismatch')
    return m


def source(manifest, cache):
    path = Path(cache).resolve()/manifest['source_commit']
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(['git', '-C', str(ROOT), 'worktree', 'add', '--detach',
                        str(path), manifest['source_commit']], check=True)
    actual = subprocess.check_output(['git', '-C', str(path), 'rev-parse', 'HEAD'],
                                     universal_newlines=True).strip()
    if actual != manifest['source_commit']:
        raise SystemExit('Source checkout commit mismatch')
    for name, expected in manifest['source_sha256'].items():
        if hashlib.sha256((path/name).read_bytes()).hexdigest() != expected:
            raise SystemExit('Source content mismatch: '+name)
    if hashlib.sha256((path/manifest['file_list']).read_bytes()).hexdigest() != manifest['file_list_sha256']:
        raise SystemExit('File-list content mismatch')
    return path


def course(command):
    subprocess.run(['bash', '-c', 'set -e\nsource /home/projects/Modules/init/bash\n'
                    'module load synopsys/2022 cadence/2022\nexec "$@"',
                    'axi3-course']+list(map(str, command)), check=True, cwd=str(ROOT))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('action', choices=['describe', 'build', 'test', 'implementation'])
    p.add_argument('variant', choices=NAMES)
    p.add_argument('--output')
    p.add_argument('--cache', default='/tmp/axi3-delivery-sources')
    p.add_argument('--seeds', nargs='+', type=int, default=[1, 7, 42, 2026, 920819])
    a = p.parse_args()
    m = load(a.variant)
    if a.action == 'describe':
        print(json.dumps(m, indent=2)); return
    if not a.output:
        p.error('--output must name a fresh output directory')
    out = Path(a.output).resolve()
    if out.exists():
        p.error('Output already exists; use a new run-id')
    src = source(m, a.cache)
    if a.action == 'build':
        out.mkdir(parents=True)
        files = [str(src/n) for n in (src/m['file_list']).read_text().splitlines() if n.strip()]
        (out/'rtl.f').write_text('\n'.join(files)+'\n')
        (out/'variant.json').write_text(json.dumps(m, indent=2)+'\n')
        course(['vcs', '-full64', '-sverilog', '-assert', 'svaext+enable_hier',
                '+define+'+m['compile_defines'][0], '-f', out/'rtl.f',
                '-top', 'axi_interconnect_top', '-o', out/'simv',
                '-Mdir='+str(out/'csrc'), '-l', out/'compile.log'])
    elif a.action == 'test':
        args = ['python3', ROOT/'scripts/run_architecture.py', '--profile', str(m['profile']),
                '--source', src, '--final', '--seeds']+list(map(str, a.seeds))+['--output', out]
        if a.variant == 'baseline':
            args += ['--baseline']
        course(args)
    else:
        course(['python3', ROOT/'scripts/run_lrc_implementation.py', '--source', src,
                '--arch-profile', str(m['profile']), '--clock-ns', '6', '--output', out])


if __name__ == '__main__':
    main()

"""Static interface checks; run run_regression.py for functional verification."""

from collections import Counter
from pathlib import Path
import re
import subprocess
import sys

try:
    import pyslang
except ImportError:
    sys.exit('Install pyslang==12.1.0 before running this checker.')


def main():
    root = Path(__file__).resolve().parents[1]
    compilation = pyslang.ast.Compilation()
    sources = (root / 'rtl/files.f').read_text(encoding='utf-8').splitlines()
    for source in sources:
        if source.strip():
            compilation.addSyntaxTree(
                pyslang.syntax.SyntaxTree.fromFile(str(root / source.strip()))
            )
    hierarchy = compilation.getRoot()
    diagnostics = compilation.getAllDiagnostics()
    report = pyslang.DiagnosticEngine.reportAll(compilation.sourceManager, diagnostics)
    if report:
        print(report)
    if compilation.hasIssuedErrors or compilation.hasFatalErrors:
        sys.exit('FAIL: SystemVerilog compilation errors.')

    tops = [instance.name for instance in hierarchy.topInstances]
    if tops != ['axi_interconnect_top']:
        sys.exit(f'FAIL: unexpected top instances: {tops}')
    instances = Counter()

    def visit(symbol):
        if symbol.kind == pyslang.ast.SymbolKind.Instance:
            instances[symbol.definition.name] += 1

    hierarchy.visit(visit)
    expected = Counter({
        'axi_interconnect_top': 1,
        'axi_master_tracker': 1,
        'axi_read_path': 1,
        'axi_write_path': 1,
        'axi_addr_decoder': 4,
        'axi_arbiter': 4,
    })
    if instances != expected:
        sys.exit(f'FAIL: hierarchy mismatch: {instances}')

    package = compilation.getPackage('axi3_pkg')
    widths = {'m_req_t': 238, 's_req_t': 241, 'm_rsp_t': 142, 's_rsp_t': 144}
    for name, expected_width in widths.items():
        actual = package.find(name).bitWidth
        if actual != expected_width:
            sys.exit(f'FAIL: {name} width {actual}, expected {expected_width}')

    # Include staged, tracked and new project files, respecting .gitignore.
    listing = subprocess.check_output(
        ['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z'],
        cwd=root,
    ).decode('utf-8')
    cjk = re.compile('[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U000323af]')
    for name in sorted(set(listing.split('\0')) - {''}):
        path = root / name
        if path.suffix not in {'.sv', '.md', '.py', '.f'} or not path.is_file():
            continue
        for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
            if cjk.search(line):
                sys.exit(f'FAIL: CJK character in {name}:{number}')

    print(f'PASS: pyslang {pyslang.__version__}; {len(sources)} SV files; '
          f'{len(diagnostics)} diagnostics; 1 top and 11 descendant instances; '
          'record widths and CJK scan checked.')
    print('This command checks syntax only; run scripts/run_regression.py for simulation.')


if __name__ == '__main__':
    main()

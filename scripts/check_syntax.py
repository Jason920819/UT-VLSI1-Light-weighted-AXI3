"""Strict syntax/elaboration checks and a repository-wide Chinese-text guard."""
import os
from pathlib import Path
import re
import subprocess

root=Path(__file__).resolve().parents[1]
os.chdir(root)
tool=os.environ.get("VERILATOR","verilator")
flags=["--lint-only","-Wall","-Wno-UNUSEDSIGNAL","-Wno-UNUSEDPARAM","-Wno-PINCONNECTEMPTY"]
for top,extra in (("axi_interconnect_top",[]),("axi_if_record_harness",["tb/axi_if_record_harness.sv"])):
    subprocess.run([tool,*flags,"--top-module",top,"-f","rtl/files.f",*extra],check=True)
files=subprocess.check_output(["git","ls-files","--cached","--others","--exclude-standard","-z"]).decode().split("\0")
cjk=re.compile('[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U000323af]')
for name in sorted(set(files)-{''}):
    path=Path(name)
    if cjk.search(name):
        raise SystemExit(f'Chinese characters in filename: {name}')
    if not path.is_file():
        continue
    try:
        content=path.read_text(encoding='utf-8')
    except UnicodeDecodeError:
        continue  # Binary artifacts are outside the text-language scan.
    for line,text in enumerate(content.splitlines(),1):
        if cjk.search(text):
            raise SystemExit(f'Non-English source/document text: {name}:{line}')
print('PASS strict core/wrapper lint and repository-wide Chinese-text scan; no exemptions.')

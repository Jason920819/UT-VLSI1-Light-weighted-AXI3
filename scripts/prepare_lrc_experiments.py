"""Create isolated worktrees for the measured RTL experiments (Python 3.6+).

All patches apply independently to the recorded unmodified baseline. Existing
directories are rejected. No branch, baseline tag, or main ref is moved.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = "327a5736187d0206e9cf7e5b874063c2ce95fd91"
VARIANTS = ["baseline", "A", "B", "C", "AB", "feature4"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True)
    parser.add_argument("--variants", nargs="+", choices=VARIANTS, default=VARIANTS)
    args = parser.parse_args()
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=False)
    manifest = {"baseline_commit": BASE, "variants": {}}
    for name in args.variants:
        dest = output / name
        subprocess.check_call(["git", "worktree", "add", "--detach", str(dest), BASE], cwd=str(ROOT))
        if name != "baseline":
            patch = ROOT / "experiments/patches" / (name + ".patch")
            subprocess.check_call(["git", "apply", str(patch)], cwd=str(dest))
        for script in ["run_lrc_simulation.py", "run_lrc_simulation.sh",
                       "run_lrc_implementation.py", "run_lrc_implementation.sh",
                       "run_gate_regression.py", "run_extended_bursts.py"]:
            shutil.copy2(str(ROOT / "scripts" / script), str(dest / "scripts" / script))
        shutil.copytree(str(ROOT / "flow"), str(dest / "flow"))
        manifest["variants"][name] = {
            "path": str(dest), "max_success_beats": 4 if name == "feature4" else 2,
            "rtl_sha256": {str(p.relative_to(dest)): hashlib.sha256(p.read_bytes()).hexdigest()
                           for p in sorted((dest / "rtl").rglob("*.sv"))}}
    (output / "experiments.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print("Prepared experiments in " + str(output))


if __name__ == "__main__":
    main()

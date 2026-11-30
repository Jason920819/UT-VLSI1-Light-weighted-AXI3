# Isolated LRC experiments

Every patch in `patches/` applies independently to commit
`327a5736187d0206e9cf7e5b874063c2ce95fd91`. This commit integrates the
English baseline and the previously verified VCS runner; its RTL and fixed
testbenches match the original baseline reference
`2a1e8b627bee7cbfbe5aaac0ace28c454c413d0d`. The remote release tag was already
reissued to the integrated commit on November 14; this experiment does not move it.
Do not apply these patches to the already optimized working tree.

| Variant | Change | Decision |
| --- | --- | --- |
| baseline | Unmodified baseline RTL | Reference |
| A | Equivalent narrow address legality check | Retained in the delivery RTL |
| B | One-hot masked AR/AW payload selection | Rejected: no measured benefit |
| C | Two-entry read response queue | Rejected for the default area objective |
| AB | A and B together | Rejected in favor of A alone |
| feature4 | A with optional four-beat INCR support | Separate optional feature |

Prepare fresh worktrees, then execute on LRC:

```bash
python3 scripts/prepare_lrc_experiments.py --output /tmp/axi3-experiments
cd /tmp/axi3-experiments/A
bash scripts/run_lrc_simulation.sh --candidate --coverage --output /tmp/axi3-A-rtl
bash scripts/run_lrc_implementation.sh --output /tmp/axi3-A-ppa --clock-ns 6
source /home/projects/Modules/init/bash
module load synopsys/2022
python3 scripts/run_gate_regression.py \
  --netlist /tmp/axi3-A-ppa/apr/routed.v --output /tmp/axi3-A-gate
```

Repeat the RTL and PPA commands independently in `baseline`, `B`, `C`, and
`AB`; baseline mode does not require `--candidate`. All use the same fixed
testbench and benchmark. Output directories must not already exist.

For the optional feature:

```bash
cd /tmp/axi3-experiments/feature4
# Default two-beat configuration: unchanged frozen regression.
bash scripts/run_lrc_simulation.sh --candidate --coverage --output /tmp/axi3-feature-off
source /home/projects/Modules/init/bash
module load synopsys/2022
python3 scripts/run_extended_bursts.py --output /tmp/axi3-feature-on
bash scripts/run_lrc_implementation.sh --max-beats 4 \
  --clock-ns 6 --output /tmp/axi3-feature-ppa
```

The feature runner creates an additional testbench entry point from the frozen
helpers and monitors. It does not edit `tb/tb_axi_interconnect.sv`. The old
baseline length-rejection expectations apply to the default two-beat mode;
feature mode deliberately accepts lengths of three and four beats and has a
separate suite. Only configurations 2 and 4 have been validated.

The address-equivalence test can be repeated in variant A:

```bash
vcs -full64 -sverilog rtl/common/axi3_pkg.sv flow/lrc/tb_address_equivalence.sv \
  -top tb_address_equivalence -o /tmp/axi3-address-equivalence \
  -Mdir=/tmp/axi3-address-equivalence-csrc
/tmp/axi3-address-equivalence +ntb_random_seed=1
```

`collect_lrc_implementation.py` accepts the PPA parent directory and a JSON
mapping of regression names to their output directories. It archives text
evidence and computes the comparison table. See
[`docs/lrc_implementation_report.md`](../docs/lrc_implementation_report.md)
for measured results, limitations, and feature trade-offs.

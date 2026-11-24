#!/usr/bin/env bash
# Run identical positive/negative workloads against four independently built designs.
# Tool databases and transcripts remain in a fresh local evidence directory.
set -euo pipefail
source /home/projects/Modules/init/bash
module load synopsys/2022 cadence/2022
cd "$(dirname "$0")/.."
out=${1:?Usage: bash scripts/run_final_validation.sh NEW_EVIDENCE_DIR BASELINE_CHECKOUT}
baseline=${2:?Provide a checkout of the verified baseline-v1.0.0 commit}
mkdir "$out"
out=$(cd "$out" && pwd)
baseline=$(cd "$baseline" && pwd)
seeds=(1 7 42 2026 920819 314159 271828 104729)
for variant in baseline p0 p3 p7; do
  profile=${variant#p}; source_args=(); rtl_source=$(pwd)
  if [[ $variant == baseline ]]; then
    profile=0; source_args=(--baseline --source "$baseline"); rtl_source=$baseline
  fi
  python3 scripts/run_architecture.py --profile "$profile" "${source_args[@]}" \
    --final --seeds "${seeds[@]}" --output "$out/rtl/$variant"
  python3 scripts/run_lrc_implementation.py --arch-profile "$profile" \
    --source "$rtl_source" --clock-ns 6 --output "$out/ppa/$variant"
  python3 scripts/run_architecture.py --profile "$profile" "${source_args[@]}" \
    --final --seeds "${seeds[@]}" --netlist "$out/ppa/$variant/apr/routed.v" \
    --output "$out/gate/$variant"
done
python3 scripts/collect_final_validation.py --runs "$out" --output "$out/aggregate"

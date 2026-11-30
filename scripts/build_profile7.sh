#!/usr/bin/env bash
# Explicit delivery build: FAST + EARLY + SPLIT, one/two-beat successful INCR.
set -euo pipefail
source /home/projects/Modules/init/bash
module load synopsys/2022
cd "$(dirname "$0")/.."
out=${1:?Usage: bash scripts/build_profile7.sh NEW_OUTPUT_DIRECTORY}
mkdir "$out"
exec vcs -full64 -sverilog -assert svaext+enable_hier \
  +define+AXI3_ARCH_PROFILE=7 -f rtl/files.f -top axi_interconnect_top \
  -o "$out/simv" -Mdir="$out/csrc" -l "$out/compile.log"

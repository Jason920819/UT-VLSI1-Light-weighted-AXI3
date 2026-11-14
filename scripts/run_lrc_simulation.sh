#!/usr/bin/env bash
# Use the installed LRC module and its configured license server.
set -euo pipefail
source /home/projects/Modules/init/bash
module load synopsys/2022
cd "$(dirname "$0")/.."
exec python3 scripts/run_lrc_simulation.py "$@"

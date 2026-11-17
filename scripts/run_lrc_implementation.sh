#!/usr/bin/env bash
set -euo pipefail
source /home/projects/Modules/init/bash
module load synopsys/2022 cadence/2022
cd "$(dirname "$0")/.."
exec python3 scripts/run_lrc_implementation.py "$@"

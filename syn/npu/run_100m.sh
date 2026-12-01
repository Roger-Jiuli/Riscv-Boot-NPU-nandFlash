#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p logs reports/100m outputs/100m
command -v dc_shell >/dev/null 2>&1 || { echo 'ERROR: dc_shell not found in PATH' >&2; exit 127; }
if [[ ! -f "${SMIC13_LIB_DIR:-/home/design/pdk/smic13/STD/Synopsys}/smic13_tt.db" ]]; then
  echo 'ERROR: smic13_tt.db not found. Set SMIC13_LIB_DIR.' >&2
  exit 2
fi
python3 ./tools/preflight.py
set -o pipefail
dc_shell -f ./scripts/run_dc.tcl 2>&1 | tee ./logs/dc_100m.log
python3 ./tools/check_results.py --reports reports/100m --outputs outputs/100m --log logs/dc_100m.log

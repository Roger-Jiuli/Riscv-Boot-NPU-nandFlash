#!/usr/bin/env python3
"""Artifact and basic log checks, not a replacement for STA review."""
from pathlib import Path
import argparse,re,sys
ap=argparse.ArgumentParser()
ap.add_argument('--reports',default='reports/100m')
ap.add_argument('--outputs',default='outputs/100m')
ap.add_argument('--log',default='logs/dc_100m.log')
a=ap.parse_args()
reports=Path(a.reports); outputs=Path(a.outputs); log=Path(a.log)
required_reports=['check_design_precompile.rpt','check_timing_precompile.rpt','check_design_postcompile.rpt',
                  'check_timing_postcompile.rpt','qor.rpt','area.rpt','timing_max.rpt',
                  'constraint_violators.rpt','reference.rpt']
required_outputs=['npu_top_netlist.v','npu_top.ddc','npu_top.sdc']
fail=False
for f in [*(reports/n for n in required_reports),*(outputs/n for n in required_outputs),log]:
    good=f.is_file() and f.stat().st_size>0
    print(('OK ' if good else 'MISSING/EMPTY ')+str(f))
    if not good: fail=True
if log.is_file():
    s=log.read_text(errors='replace')
    if 'NPU DC 100MHz script finished' not in s:
        print('ERROR: completion marker absent');fail=True
    msgs=re.findall(r'(?im)^.*\b(?:Error|Warning):.*$',s)
    print('DC log warning/error lines:',len(msgs))
    for m in msgs[:30]:print('  ',m.strip()[:240])
    if re.search(r'(?im)^.*\bError:',s):
        print('ERROR: DC error lines present; review log');fail=True
print('RESULT CHECK:', 'FAIL' if fail else 'ARTIFACTS PRESENT; review timing/QoR manually')
sys.exit(1 if fail else 0)

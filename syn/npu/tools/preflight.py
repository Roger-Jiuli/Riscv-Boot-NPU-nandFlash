#!/usr/bin/env python3
"""Static source and filelist preflight; not a substitute for DC elaboration."""
from pathlib import Path
import re,sys
base=Path(__file__).resolve().parents[1]
paths=[]; includes=[]
for line in (base/'scripts/filelist.f').read_text().splitlines():
    line=line.strip()
    if not line or line.startswith('#'): continue
    if line.startswith('+incdir+'):
        includes.append((base/line[len('+incdir+'):]).resolve());continue
    paths.append((base/line).resolve())
failed=False
for p in includes+paths:
    if not p.exists(): print('MISSING:',p);failed=True
for p in paths:
    if p.exists() and 'module' not in p.read_text(): print('SUSPICIOUS:',p);failed=True
root=base/'../../rtl/npu'
top=(root/'npu_top.sv').resolve()
if top.exists() and not re.search(r'\bmodule\s+npu_top\b',top.read_text()):
    print('ERROR: npu_top module missing');failed=True
print(f'RTL source count: {len(paths)}, include directories: {len(includes)}')
print('Top:',top)
print('Static preflight:', 'FAIL' if failed else 'PASS (file presence only)')
sys.exit(1 if failed else 0)

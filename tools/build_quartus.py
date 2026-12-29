"""Compile the core with Quartus 17.0, the version the MiSTer template is made for.

Usage: python tools/build_quartus.py [--quartus DIR] [--seed N]
Default is C:/intelFPGA_lite/17.0. The same as opening Arcade-DeathRace.qpf and compiling:
output_files/Arcade-DeathRace.rbf. Prints resource use and setup/hold slack per clock; the log
is build/quartus.log. --seed N compiles with another fitter seed and leaves Arcade-DeathRace.qsf
as it was.
"""
import argparse, re, shutil, subprocess, sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
ap=argparse.ArgumentParser()
ap.add_argument('--quartus',default='C:/intelFPGA_lite/17.0')
ap.add_argument('--seed',type=int)
a=ap.parse_args()
qsh=Path(a.quartus)/'quartus/bin64/quartus_sh.exe'
if not qsh.exists(): sys.exit(f'quartus_sh not found at {qsh}')
# Compilation databases are version specific; this is always a full compile.
for d in ('db','incremental_db','output_files'): shutil.rmtree(root/d,ignore_errors=True)
(root/'build').mkdir(exist_ok=True)
log=root/'build/quartus.log'
qsf=root/'Arcade-DeathRace.qsf'; kept=qsf.read_bytes()
try:
    if a.seed is not None:
        text,n=re.subn(rb'(-name SEED )\d+',b'\\g<1>%d'%a.seed,kept)
        if n!=1: sys.exit('no SEED line in Arcade-DeathRace.qsf')
        qsf.write_bytes(text)
    with log.open('w') as f:
        r=subprocess.run([str(qsh),'--flow','compile','Arcade-DeathRace'],cwd=root,stdout=f,stderr=subprocess.STDOUT)
finally:
    qsf.write_bytes(kept)   # Quartus rewrites it too
text=log.read_text(errors='ignore')
print(re.search(r'Version [^\n]+',text).group(0) if 'Version' in text else '')
for line in text.splitlines():
    if 'Fatal' in line or line.startswith('Error ('): print(line)
out=root/'output_files'
if r.returncode: sys.exit(f'compile failed ({r.returncode}); see {log}')
for line in (out/'Arcade-DeathRace.fit.summary').read_text().splitlines():
    if re.match(r'(Logic utilization|Total block memory|Total DSP|Total PLLs)',line): print(line)
sta=(out/'Arcade-DeathRace.sta.rpt').read_text(errors='ignore')
for m in re.finditer(r'Worst-case (\w[\w ]*?) slack is (-?[\d.]+)',sta): print(f'{m.group(1):22} {m.group(2)}')
rbf=out/'Arcade-DeathRace.rbf'
print(rbf, rbf.stat().st_size if rbf.exists() else 'missing')

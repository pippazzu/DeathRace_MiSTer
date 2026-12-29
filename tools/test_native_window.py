"""Every CRT offset of the board's own picture in Direct Video: all 256 rows inside the window,
clear of VSync, pixels unchanged. Replays the frames that test_mister_integration.py native_dv
leaves in build/vl_core/, then again without the ten-line VSync delay, which must fail in 60 of
the 96 settings. A few seconds. Needs MSYS2 ucrt64 verilator and g++.
Usage: python tools/test_native_window.py    Tables go to build/native_window/.
"""
import os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
root=Path(__file__).resolve().parents[1]
ucrt=Path('C:/msys64/ucrt64'); inc=ucrt/'share/verilator/include'
out=root/'build/native_window'; out.mkdir(parents=True,exist_ok=True)
env=os.environ.copy()
env['PATH']=f"{ucrt/'bin'};C:/msys64/usr/bin;"+env['PATH']
env['VERILATOR_ROOT']=(ucrt/'share/verilator').as_posix()
env['TMP']=env['TEMP']=env['TMPDIR']=str(out)
traces={g:root/f'build/vl_core/{g}/native.trace' for g in ('rom_dr','rom_derby')}
for t in traces.values():
    if not t.exists(): sys.exit(f'{t} is missing: run tools/test_mister_integration.py native_dv first')
for old in out.glob('Vnative_window*'): old.unlink()
def run(*c): subprocess.run([str(x) for x in c],env=env,cwd=root,check=True)
run(ucrt/'bin/verilator_bin.exe','--cc','-O3','-Wno-fatal','-Wno-lint','-Wno-style','--top-module','native_window','-Mdir',out.as_posix(),
    'rtl/deathrac_video.v','sim/dv_window.v','sim/native_window.v')
exe=out/'native_window.exe'
run(ucrt/'bin/g++.exe','-static','-O3','-w','-I',out,'-I',inc,'-I',inc/'vltstd',*sorted(out.glob('Vnative_window*.cpp')),
    'sim/native_window.cpp',inc/'verilated.cpp',inc/'verilated_threads.cpp','-o',exe)
def sweep(job):
    game,baseline=job
    r=subprocess.run([str(exe),str(traces[game]),*(['baseline'] if baseline else [])],env=env,capture_output=True,text=True)
    (out/f"{game}{'_baseline' if baseline else ''}.csv").write_text(r.stdout)
    want='96 settings, 60 failures' if baseline else '96 settings, 0 failures'
    ok=r.stderr.strip()==want and r.returncode==int(baseline)
    print('PASS' if ok else 'FAIL',game,'without the delay:' if baseline else 'as built:',r.stderr.strip(),flush=True)
    return not ok
with ThreadPoolExecutor(4) as pool: bad=sum(pool.map(sweep,[(g,b) for g in traces for b in (False,True)]))
sys.exit(bad)

"""Every CRT offset of the 15 kHz picture: no row may fall outside the Direct Video window
or meet VSync. A few seconds. Needs MSYS2 ucrt64 verilator and g++.
Usage: python tools/test_vpos.py [VS_LINE]   (tries another VSync line)
"""
import os, re, subprocess, sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
ucrt=Path('C:/msys64/ucrt64'); inc=ucrt/'share/verilator/include'
line=sys.argv[1] if len(sys.argv)>1 else None
out=root/f'build/vl_vpos{line or ""}'; out.mkdir(parents=True,exist_ok=True)
env=os.environ.copy()
env['PATH']=f"{ucrt/'bin'};C:/msys64/usr/bin;"+env['PATH']
env['VERILATOR_ROOT']=(ucrt/'share/verilator').as_posix()
env['TMP']=env['TEMP']=env['TMPDIR']=str(out)
src=(root/'rtl/deathrac_interlace.v').read_text(encoding='utf-8')
if line: src,n=re.subn(r"VS_LINE=10'd\d+",f"VS_LINE=10'd{line}",src); assert n==1
(out/'interlace.v').write_text(src,encoding='utf-8')
def run(*c): subprocess.run([str(x) for x in c],env=env,cwd=root,check=True)
run(ucrt/'bin/verilator_bin.exe','--cc','-O3','-Wno-fatal','-Wno-lint','-Wno-style','--top-module','vl_vpos','-Mdir',out.as_posix(),
    (out/'interlace.v').as_posix(),'rtl/deathrac_video.v','sim/dv_window.v','sim/vl_vpos.v')
run(ucrt/'bin/g++.exe','-static','-O3','-w','-I',out,'-I',inc,'-I',inc/'vltstd',*sorted(out.glob('Vvl_vpos*.cpp')),
    'sim/vl_vpos.cpp',inc/'verilated.cpp',inc/'verilated_threads.cpp','-o',out/'vl_vpos.exe')
sys.exit(subprocess.run([str(out/'vl_vpos.exe')],env=env).returncode)

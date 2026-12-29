"""The whole core as MiSTer sees it: menu, then emu with the real sys/ modules in Verilator.

Checks the menu in Arcade-DeathRace.sv for bits used twice and for the labels and bits saved
settings depend on. Then builds sim/vl_core.sv + sim/vl_core.cpp (emu, hps_io, video_mixer,
video_freak; only the PLL is replaced) and runs its scenarios side by side: ROM download,
both pictures on the VGA pins, CRT offsets and width, scandoubler, crop and aspect, every
control and option, DB15 pads, and a game from coin to driving.
Needs MSYS2 ucrt64 verilator and g++, and build/rom_dr.hex and rom_derby.hex
(tools/make_mra.py). A minute and a half. Usage: python tools/test_mister_integration.py [scenario ...]
Pictures go to build/vl_core/.
"""
import os, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
root=Path(__file__).resolve().parents[1]
top=(root/'Arcade-DeathRace.sv').read_text(encoding='utf-8')
cfg=''.join(re.findall(r'"([^"]*)"',top[top.index('CONF_STR = {'):top.index('};',top.index('CONF_STR = {'))]))
assert cfg.startswith('DeathRace;;')
owners={}
def own(first,last,name):
    for bit in range(first,last+1):
        assert bit not in owners,(bit,owners.get(bit),name)
        owners[bit]=name
for item in cfg.split(';'):
    m=re.match(r'(?:P\d+)?(?:[hHdD]\d+)*[OoRrTt]\[(\d+)(?::(\d+))?\],([^,]+)',item)
    if m: own(int(m[2] or m[1]),int(m[1]),m[3])
assert [owners[i] for i in range(20,28)]==['Game time']*2+['Shifter']+['Soundboard tone']*2+['Accelerator axis']*2+['Video output']
assert owners[29]=='Speakers' and owners[37]=='User port'
assert 'Video output,As MRA,Other (15kHz/Native);' in cfg
assert 'J1,Accelerate,Drive,Reverse,Start,Coin;' in cfg
assert 'v,5;' in cfg
print('PASS menu: no bit used twice, option bits and button labels as released',flush=True)

out=root/'build/vl_core'; out.mkdir(parents=True,exist_ok=True)
ucrt=Path('C:/msys64/ucrt64'); inc=ucrt/'share/verilator/include'
env=os.environ.copy()
env['PATH']=f"{ucrt/'bin'};C:/msys64/usr/bin;"+env['PATH']
env['VERILATOR_ROOT']=(ucrt/'share/verilator').as_posix()
env['TMP']=env['TEMP']=env['TMPDIR']=str(out)
def run(*cmd,**kw): return subprocess.run([str(c) for c in cmd],env=env,check=True,**kw)
# video_mixer.sv declares R_in, G_in and B_in inside a generate branch with no name. Quartus
# sees them outside it; Verilator does not. The copy declares them first and changes nothing else.
mixer=(root/'sys/video_mixer.sv').read_text(encoding='utf-8')
fixed,n=re.subn(r'\t\twire \[(?:7|DWIDTH):0\] ([RGB]_in)\s*=',r'\t\tassign \1 =',mixer)
assert n==6,'sys/video_mixer.sv has changed'
fixed=fixed.replace('generate\n\tif(GAMMA && HALF_DEPTH)','wire [DWIDTH_SD:0] R_in,G_in,B_in;\ngenerate\n\tif(GAMMA && HALF_DEPTH)').replace('generate\r\n\tif(GAMMA && HALF_DEPTH)','wire [DWIDTH_SD:0] R_in,G_in,B_in;\ngenerate\n\tif(GAMMA && HALF_DEPTH)')
assert 'wire [DWIDTH_SD:0] R_in,G_in,B_in;' in fixed,'sys/video_mixer.sv has changed'
(out/'video_mixer.sv').write_text(fixed,encoding='utf-8')
(out/'build_id.v').write_text('`define BUILD_DATE "000000"\n')
for old in [*out.glob('Vvl_core*'),*out.glob('*.log')]: old.unlink()
rtl=[f'rtl/{f}.v' for f in re.findall(r'VERILOG_FILE rtl/(\w+)\.v',(root/'files.qip').read_text())]
sys_=[f'sys/{f}' for f in ['hps_io.sv','video_freak.sv','gamma_corr.sv','scandoubler.v','hq2x.sv','video_freezer.sv','math.sv']]
run(ucrt/'bin/verilator_bin.exe','--cc','-O3','--x-assign','fast','--x-initial','fast','--output-split','4000',
    '-Wno-fatal','-Wno-lint','-Wno-style','-Wno-PROCASSWIRE','-Wno-PINMISSING','-Irtl','-I'+out.as_posix(),'-I.',
    '--top-module','vl_core','-Mdir',out.as_posix(),*rtl,'sim/dv_window.v','sim/vl_core.sv','Arcade-DeathRace.sv',*sys_,(out/'video_mixer.sv').as_posix(),
    stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,cwd=root)
jobs=max(2,(os.cpu_count() or 4)//2)
cc=['-O3','-march=native','-w','-faligned-new','-I',out,'-I',inc,'-I',inc/'vltstd']
parts=[*sorted(out.glob('Vvl_core*.cpp')),root/'sim/vl_core.cpp',inc/'verilated.cpp',inc/'verilated_threads.cpp']
with ThreadPoolExecutor(jobs) as pool:
    objs=list(pool.map(lambda p:(run(ucrt/'bin/g++.exe',*cc,'-c',p,'-o',out/(p.stem+'.o'),cwd=out),out/(p.stem+'.o'))[1],parts))
exe=out/'vl_core.exe'
run(ucrt/'bin/g++.exe','-static',*objs,'-o',exe,cwd=out)
dr,derby='rom_dr','rom_derby'
runs=[('native_dv',dr),('native_dv',derby),('play',dr),('steering',dr),('wheels',dr),('controls',dr),('interlaced',dr),('interlaced',derby),('native',dr),('native',derby),('vmode',dr),('vmode15',dr),('width',dr),('crop',dr),('doubler',dr),('userport',dr)]
if sys.argv[1:]: runs=[r for r in runs if r[0] in sys.argv[1:]]; assert runs,'no such scenario'
def play(job):
    what,rom=job; pics=out/rom; pics.mkdir(exist_ok=True); t=time.time()
    r=subprocess.run([str(exe),what,f'build/{rom}.hex',pics.as_posix()],cwd=root,capture_output=True,text=True)
    lines=[l for l in (r.stdout+r.stderr).splitlines() if 'readmem' not in l]
    print('\n'.join([*lines[:20],f'  {rom}, {time.time()-t:.0f} s'+('' if r.returncode==0 else f', exit {r.returncode}')]),flush=True)
    return r.returncode!=0
with ThreadPoolExecutor(jobs) as pool: bad=sum(pool.map(play,runs))
sys.exit(bad)

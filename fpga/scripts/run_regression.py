"""Run RTL testbenches with Vivado, Icarus or Verilator; keep artifacts outside the repo."""
import hashlib, tempfile
import argparse, json, os, shutil, subprocess, sys, time
from pathlib import Path

def model_key(root, launcher, args, files):
    # Include library search inputs and headers, but not runtime stimuli.
    digest=hashlib.sha256(json.dumps([str(launcher),args,list(map(str,files))]).encode())
    inputs=set(files+[launcher,Path(__file__)])
    for folder in (root/'rtl',root/'sim',files[-1].parent):
        inputs.update(p for p in folder.rglob('*') if p.suffix in ('.v','.vh','.sv','.svh'))
    # The portable Windows launcher delegates to these binaries.
    for tool in ('verilator_bin.exe','g++.exe','mingw32-make.exe'):
        path=launcher.parent/'ucrt64/bin'/tool
        if path.is_file(): inputs.add(path)
    for path in sorted(inputs):
        digest.update(str(path).encode()+b'\0'+hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('--repo',type=Path,default=Path(__file__).resolve().parents[2])
    ap.add_argument('--output',type=Path,required=True)
    simulator=ap.add_mutually_exclusive_group(required=True)
    simulator.add_argument('--vivado-bin',type=Path)
    simulator.add_argument('--iverilog-bin',type=Path)
    simulator.add_argument('--verilator',type=Path,help='Path to Verilator executable or Windows launcher')
    ap.add_argument('--cache',type=Path,help='Trusted local Verilator executable cache outside the repo')
    ap.add_argument('--adc-dat',type=Path,help='Replay one VaporView waveform.dat ADC scan instead of tests')
    ap.add_argument('--channel',type=int,choices=[0,1])
    ap.add_argument('--cycle',type=int)
    ap.add_argument('--reference-hz',type=int,help='Reconstructed tone, phase zero at scan start')
    ap.add_argument('tests',nargs='*')
    a=ap.parse_args(); repo=a.repo.resolve(); root=repo/'fpga'; output=a.output.resolve()
    if output.is_relative_to(repo) or output in repo.parents:
        ap.error('Regression output must be outside the repository and its ancestors')
    if output.exists(): ap.error('Use a new regression output directory')
    if not (root/'scripts/sources.json').is_file(): ap.error('Not a formal FPGA repository')
    if a.cache:
        a.cache=a.cache.resolve()
        if not a.verilator or a.cache.is_relative_to(repo) or a.cache in repo.parents:
            ap.error('--cache requires Verilator and a separate directory outside the repository')
        a.cache.mkdir(parents=True,exist_ok=True)
    if a.adc_dat:
        if not a.verilator or a.tests or not 0 < (a.reference_hz or 0) < 250000:
            ap.error('--adc-dat requires --verilator, --reference-hz (1..249999) and no test names')
    elif any(v is not None for v in (a.channel,a.cycle,a.reference_hz)):
        ap.error('Replay options require --adc-dat')
    output.mkdir(parents=True)
    sources=[root/p for p in json.loads((root/'scripts/sources.json').read_text())['rtl']]
    models=list((root/'sim').glob('*/models/*.v'))+list((root/'sim/common').glob('*.v'))
    tests={p.stem:p for p in (root/'tests').rglob('tb_*.v')}
    if a.adc_dat:
        tests={'tb_adc_replay':root/'sim/tb_adc_replay.v'}
    selected=a.tests or sorted(tests)
    unknown=set(selected)-tests.keys()
    if unknown: ap.error('Unknown tests: '+', '.join(sorted(unknown)))
    work=output/'work';work.mkdir(exist_ok=True)
    if 'tb_dila_filter_precision' in selected:
        with (output/'precision_vectors.log').open('w',encoding='utf8') as fp:
            subprocess.run([sys.executable, str(root/'scripts/generate_dlia_precision_vectors.py'),
                            '--output', str(work)], stdout=fp, stderr=subprocess.STDOUT, check=True)
    if 'tb_dila_sos_precision' in selected:
        with (output/'sos_vectors.log').open('w',encoding='utf8') as fp:
            subprocess.run([sys.executable, str(root/'scripts/generate_dlia_sos_vectors.py'),
                            '--output', str(work)], stdout=fp, stderr=subprocess.STDOUT, check=True)
    for f in [root/'rtl/wms/sine_q31.mem']+list((root/'sim').glob('*/vectors/*')):
        if f.is_file():shutil.copyfile(f,work/f.name)
    if a.adc_dat:
        from adc_replay import prepare
        prepare(a.adc_dat,a.channel or 0,a.cycle,a.reference_hz,work)
    inc=[root/'rtl/include',root/'rtl/adc',root/'rtl/dila',root/'sim/system/vectors']
    glbl=a.vivado_bin.parent/'data/verilog/src/glbl.v' if a.vivado_bin else None
    def run(tool,args,log,timeout=3600):
        suffix=('.bat' if a.vivado_bin else '.exe') if os.name=='nt' else ''
        exe=tool if a.verilator else (a.vivado_bin or a.iverilog_bin)/(tool+suffix)
        cmd=[str(exe)]+list(map(str,args))
        with log.open('w',encoding='utf8') as fp:
            proc=subprocess.run(cmd,cwd=work,stdout=fp,stderr=subprocess.STDOUT,timeout=timeout)
        text=log.read_text(encoding='utf8',errors='replace')
        if proc.returncode or 'ERROR:' in text or 'Fatal:' in text or 'FATAL:' in text:
            raise RuntimeError(str(log)+'\n'+text[-3500:])
        return text
    flags=[]
    for d in inc: flags += ['-i' if a.vivado_bin else '-I',d]
    if a.vivado_bin:
        project=work/'sources.prj'
        wrappers = {'tb_dac_fast_dual': {'tb_dac_serial_dual','tb_dac_ddr_dual'},
                    'tb_vapor_ad4630_dual_integration': {'tb_vapor_serial_fast','tb_vapor_ad4630_fast','tb_vapor_native_dual'}}
        shared = [tests[n] for n,users in wrappers.items() if n not in selected and users.intersection(selected)]
        project.write_text(''.join('verilog work '+chr(34)+str(f).replace(chr(92),'/')+chr(34)+'\n' for f in sources+models+shared+[tests[n] for n in selected]+[glbl]))
        run('xvlog',flags+['-prj',project],output/'compile.log')
    results=[]
    for name in selected:
        started=time.time()
        try:
            if a.vivado_bin:
                run('xelab',[name,'glbl','-mt','4','-L','unisims_ver','-timescale','1ns/1ps','-s',name+'_sim'],output/(name+'_elab.log'))
                text=run('xsim',[name+'_sim','-runall'],output/(name+'.log'))
            elif a.verilator:
                obj=work/('obj_'+name)
                args=['--binary','--timing','--assert','-j','6','-Wno-fatal',
                      '--top-module',name,'--Mdir',obj.name]+['-y',tests[name].parent.as_posix()]+['-I'+d.as_posix() for d in inc]
                files=sources+models+[tests[name]]
                exe=obj/('V'+name+('.exe' if os.name=='nt' else ''))
                launcher=a.verilator.resolve()
                cached=a.cache/(model_key(root,launcher,args,files)+exe.suffix) if a.cache else None
                hit=cached is not None and cached.is_file()
                if hit:
                    obj.mkdir(exist_ok=True)
                    shutil.copy2(cached,exe)
                else:
                    filelist=work/(name+'.f')
                    filelist.write_text(''.join('"'+p.as_posix()+'"\n' for p in files))
                    run(launcher,args+['-f',filelist.name],output/(name+'_compile.log'))
                    if cached:
                        with tempfile.TemporaryDirectory(dir=a.cache) as tmp:
                            shutil.copy2(exe,tmp)
                            (Path(tmp)/exe.name).replace(cached)
                text=run(exe,[],output/(name+'.log'))
                if '$finish' not in text or 'FAIL' in text:
                    raise RuntimeError('Abnormal Verilator completion: '+name)
            else:
                executable=work/(name+'.vvp')
                # Some small wrapper benches instantiate another tb module.
                # Compile the test library, then elaborate only the chosen top.
                run('iverilog',['-g2005','-s',name,'-o',executable]+flags+sources+models+list(tests.values()),output/(name+'_compile.log'))
                text=run('vvp',[executable],output/(name+'.log'))
            if 'PASS' not in text or (a.vivado_bin and '$finish called at time' not in text):
                raise RuntimeError('Missing PASS or normal testbench completion: '+name)
            item={'test':name,'pass':True,'seconds':round(time.time()-started,2)}
            if a.cache: item['cache_hit']=hit
        except Exception as e:
            item={'test':name,'pass':False,'error':str(e),'seconds':round(time.time()-started,2)}
        results.append(item);(output/'results.json').write_text(json.dumps(results,indent=2))
        print(json.dumps(item),flush=True)
    if not all(x['pass'] for x in results):raise SystemExit(1)
    print('FORMAL_REGRESSION_PASS count='+str(len(results)))
if __name__=='__main__':main()

#!/usr/bin/env python3
"""Matched CPU/custom and CPU/HWPE execution on one shared-memory RTL system."""
from pathlib import Path
import argparse
import collections
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOFTWARE = ROOT / 'sw'


def find_compiler():
    """Return the RISC-V compiler, or exit with a clear message."""
    configured = os.environ.get('RISCV_GCC')
    if configured:
        candidate = Path(configured).expanduser()
        if not candidate.is_file():
            raise SystemExit(f'RISCV_GCC points at a missing file: {candidate}')
        return str(candidate.resolve())
    for name in ('riscv32-corev-elf-gcc', 'riscv-none-elf-gcc'):
        found = shutil.which(name)
        if found:
            return str(Path(found).resolve())
    raise SystemExit(
        'No RISC-V compiler found. Set RISCV_GCC to a riscv32-corev-elf-gcc '
        'or riscv-none-elf-gcc executable and rerun.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build-dir', type=Path)
    parser.add_argument('--results', type=Path, default=ROOT/'Reports/Results/HWPE_Integrated_2026-11-16')
    parser.add_argument('--latencies', default='1,3')
    parser.add_argument('--variants', default='software,hwpe')
    parser.add_argument('--datasets', default='synthetic,nmnist')
    parser.add_argument('--profiles', default='off,on')
    args = parser.parse_args()
    build = (args.build_dir or Path(tempfile.mkdtemp(prefix='snn_hwpe_integrated_'))).resolve()
    build.mkdir(parents=True, exist_ok=True)
    results = args.results.resolve()
    results.mkdir(parents=True, exist_ok=True)
    for name,target in [('project',ROOT),('software',SOFTWARE)]:
        link=build/name
        if not link.exists(): link.symlink_to(target, target_is_directory=True)
    print('Build:',build,flush=True)
    print('Results:',results,flush=True)
    print('Software baseline: custom-ISA hybrid (SNN_IMPL=2, SNN_SIMD_HYBRID=1), '
          'not scalar C',flush=True)
    gcc = find_compiler()
    prefix=gcc.removesuffix('gcc')
    march='rv32imc_zicsr_xcvsimd_xcvmem_xcvhwlp'
    all_commands=[]

    def run(command, logname, timeout=300):
        command=list(map(str,command))
        all_commands.append({'command':command,'cwd':str(build),'log':logname})
        proc=subprocess.run(command,cwd=build,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=timeout)
        (results/logname).write_text('COMMAND: '+' '.join(command)+'\n'+proc.stdout)
        if proc.returncode:
            print(proc.stdout[-12000:],flush=True)
            raise SystemExit(f'Command failed ({proc.returncode}), see {results/logname}')
        return proc.stdout

    run([gcc,'--version'],'compiler.log')
    sim=build/'project/Simulation/snn'
    rtl=build/'project/cv32e40p/rtl'
    lines=[]
    for line in (ROOT/'cv32e40p/cv32e40p_manifest.flist').read_text().splitlines():
        line=line.strip()
        if not line or line.startswith('//'): continue
        if line.endswith(('cv32e40p_tb_wrapper.sv','cv32e40p_tracer_pkg.sv')): continue
        lines.append(line.replace('${DESIGN_RTL_DIR}',str(rtl)))
    lines.append(str(rtl/'hwpe.sv'))
    (build/'rtl.f').write_text('\n'.join(lines)+'\n')
    rtl_files=[Path(line) for line in lines if not line.startswith('+') and Path(line).is_file()]
    rtl_hash=hashlib.sha256((''.join(p.read_text() for p in rtl_files)+(ROOT/'Simulation/snn_hwpe/tb.sv').read_text()).encode()).hexdigest()
    stamp=build/'rtl.sha256'
    if not stamp.exists() or stamp.read_text()!=rtl_hash:
        print('Building shared CPU+HWPE simulator...',flush=True)
        run(['verilator','--binary','--timing','--assert','--top-module','tb_hwpe','-Wno-fatal','-j','4',
             '--Mdir',build/'obj','-f',build/'rtl.f',build/'project/Simulation/snn_hwpe/tb.sv'],'build.log',600)
        stamp.write_text(rtl_hash)
    summaries=[]
    for variant in args.variants.split(','):
        assert variant in ('software','hwpe')
        for dataset in args.datasets.split(','):
            assert dataset in ('synthetic','nmnist')
            for profile_name in args.profiles.split(','):
                profile=profile_name=='on'
                assert profile_name in ('on','off')
                name=f'{variant}_{dataset}'+('_profile' if profile else '')
                flags=['-O2','-Wall','-Wextra','-DSNN_TEST','-DSNN_IMPL=2','-DSNN_SIMD_HYBRID=1',
                       f'-DSNN_HWPE={int(variant=="hwpe")}',f'-DSNN_PROFILE={int(profile)}',
                       f'-march={march}','-mabi=ilp32','-g','-ffreestanding','-fno-builtin','-nostdlib',
                       '-ffunction-sections','-fdata-sections','-Wl,--gc-sections,--build-id=none']
                if dataset=='nmnist': flags.append('-DSNN_RECORDED_TEST=1')
                source='snn_hwpe.c' if variant=='hwpe' else 'snn.c'
                elf=build/f'{name}.elf'
                image=build/f'{name}.hex'
                print('Compiling',name,flush=True)
                run([gcc,*flags,'-T',sim/'link.ld',build/'project/Simulation/hello_world/start.S',
                     build/'software/test_main.c',build/'software'/source,sim/'runtime.c','-lgcc','-o',elf],name+'_compile.log')
                disassembly=run([prefix+'objdump','-d',elf],name+'.dis')
                run([prefix+'objcopy','-O','verilog',elf,image],name+'_image.log')
                if variant=='software':
                    assert re.search(r'\bcv\.(?:setup|starti)\b',disassembly), 'No hardware loops'
                    assert re.search(r'\bcv\.lhu\s+[^\n]*\([^)]*\),2',disassembly), 'No post-increment spike loads'
                    words=[int(w,16) for w in re.findall(r'^\s*[0-9a-f]+:\s+([0-9a-f]{8})\s',disassembly,re.M)]
                    for funct7 in (0,1):
                        assert any((w&0xfe00707f)==((funct7<<25)|(5<<12)|0x2b) for w in words), 'Missing custom arithmetic'
                for latency in map(int,args.latencies.split(',')):
                    key=f'{name}_latency{latency}'
                    print('Running',key,flush=True)
                    output=run([build/'obj/Vtb_hwpe',f'+firmware={image}',f'+latency={latency}'],key+'.log',600)
                    assert 'SNN TEST PASS' in output and 'RTL PASS: program exited with code 0' in output, key
                    check=re.search(r'TOTAL: (\d+) / (\d+) passed',output)
                    expected=(344 if dataset=='synthetic' else 712)+(2 if profile and variant=='software' else 0)
                    assert check and int(check[1])==int(check[2])==expected,(key,check.groups() if check else None,expected)
                    label='Synthetic' if dataset=='synthetic' else 'Recorded'
                    cycles=int(re.search(label+r' inference cycles \(host = 0\): (\d+)',output)[1])
                    phases=collections.Counter()
                    for phase,value in re.findall(r'^  ([\w /]+): (\d+) cycles$',output,re.M): phases[phase]+=int(value)
                    row={'variant':variant,'dataset':dataset,'profile':profile,'latency':latency,'cycles':cycles,
                         'checks':expected,
                         'baseline':('custom-ISA hybrid (SNN_IMPL=2, SNN_SIMD_HYBRID=1)'
                                     if variant=='software' else 'HWPE MMIO driver'),
                         'phases':dict(phases),'log':key+'.log'}
                    row['sequences']=[dict(sequence=int(a),raw=int(b),steps=int(c),cycles=int(d))
                                      for a,b,c,d in re.findall(r'(?:Sequence|Recording) (\d+):[^\n]*?raw events=(\d+) active timesteps=(\d+) inference cycles=(\d+)',output)]
                    assert sum(s['cycles'] for s in row['sequences'])==cycles,key
                    if dataset=='nmnist':
                        match=re.search(r'Recorded classification correct: (\d+) / (\d+)',output)
                        assert match and int(match[1])==int(match[2])==10,key
                        row['prediction_summary']=match[0]
                    summaries.append(row)
                    print(f'PASS {key}: {expected}/{expected}, inference={cycles:,} cycles',flush=True)
    sources=['cv32e40p/rtl/hwpe.sv','Simulation/snn_hwpe/tb.sv','sw/snn.c',
             'sw/snn_hwpe.c','sw/snn.h','sw/test_main.c',
             'sw/snn_params.h','sw/snn_smoke_vectors.h','sw/snn_nmnist_vectors.h']
    manifest={'platform':'Matched standalone CV32E40P + HWPE, four shared data banks, separate instruction read port',
              'baseline':'the software variant is the custom-ISA hybrid (SNN_IMPL=2, SNN_SIMD_HYBRID=1), not scalar C',
              'polling':True,'compiler':gcc,'march':march,'build_dir':str(build),'runs':summaries,'commands':all_commands,
              'timer_scope':'mcycle around snn_process_step: raw-event filtering, all job-register writes, trigger, CPU polling, required counter readback and bitmap clearing; debug voltage reads/assertions/printing excluded for both variants',
              'source_hashes':{s:hashlib.sha256((ROOT/s).read_bytes()).hexdigest() for s in sources}}
    (results/'summary.json').write_text(json.dumps(manifest,indent=2)+'\n')
    for s in sources:
        destination=results/'sources'/s
        destination.parent.mkdir(parents=True,exist_ok=True)
        shutil.copy2(ROOT/s,destination)
    print('Saved matched results:',results/'summary.json',flush=True)


if __name__=='__main__':
    main()

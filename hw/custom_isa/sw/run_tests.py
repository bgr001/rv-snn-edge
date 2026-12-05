#!/usr/bin/env python3
"""Run supplied component tests and synthetic inference on the host or local RTL."""
import argparse
import os
import re
from pathlib import Path
import shutil
import subprocess
import tempfile
from generate_smoke_vectors import generate

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', choices=('host', 'core'), default='host')
    parser.add_argument('--dataset', choices=('synthetic', 'nmnist'), default='synthetic',
                        help='synthetic regression inputs or exported recorded N-MNIST inputs')
    parser.add_argument('--impl', type=int, choices=(0, 1, 2), default=0,
                        help='0 = scalar; 1 = SIMD; 2 = direct/batched custom instructions on modified core')
    parser.add_argument('--profile', action='store_true',
                        help='enable diagnostic per-phase mcycle reads (adds timing overhead)')
    simd_modes = parser.add_mutually_exclusive_group()
    simd_modes.add_argument('--hybrid-simd', action='store_true',
                            help='direct when safe, batched otherwise (default for --impl 1/2)')
    simd_modes.add_argument('--batch-simd', action='store_true',
                            help='always use batches of at most 256 inputs')
    simd_modes.add_argument('--guarded-simd', action='store_true',
                            help='old direct SIMD with scalar-wide overflow fallback')
    parser.add_argument('--corev-pulp', action='store_true',
                        help='enable CORE-V extensions for scalar core comparison (automatic for impl 1/2)')
    args = parser.parse_args()
    if args.impl == 2 and args.target != 'core':
        parser.error('--impl 2 requires --target core (custom instructions have no host equivalent)')
    if (args.batch_simd or args.guarded_simd) and args.impl != 1:
        parser.error('--batch-simd and --guarded-simd require --impl 1; impl 2 always uses hybrid')
    if args.hybrid_simd and args.impl not in (1, 2):
        parser.error('--hybrid-simd requires --impl 1 or --impl 2')
    hybrid_simd = args.impl in (1, 2) and not args.batch_simd and not args.guarded_simd
    if args.target == 'host' and args.corev_pulp:
        parser.error('--corev-pulp is only meaningful with --target core')
    corev_pulp = args.impl in (1, 2) or args.corev_pulp
    if args.dataset == 'synthetic':
        generate(HERE / 'snn_smoke_vectors.h')
    else:
        from export_nmnist import export
        export()
    suffix = '_profile' if args.profile else ''
    if args.batch_simd:
        suffix = '_batch256' + suffix
    elif hybrid_simd:
        suffix = '_hybrid' + suffix
    if args.dataset == 'nmnist':
        suffix = '_nmnist' + suffix
    if args.corev_pulp and args.impl == 0:
        suffix = '_pulp' + suffix
    log_path = HERE / f'last_{args.target}_{args.impl}{suffix}.log'
    with tempfile.TemporaryDirectory(prefix='cv32-snn-', dir='/tmp') as tmp, log_path.open('w') as log:
        build = Path(tmp)
        (build / 'project').symlink_to(PROJECT, target_is_directory=True)
        (build / 'software').symlink_to(HERE, target_is_directory=True)
        src = build / 'software'
        sim = build / 'project/Simulation/snn'
        def run(command, label, timeout=180):
            print(label, flush=True)
            log.write('COMMAND: ' + ' '.join(map(str, command)) + '\n'); log.flush()
            result = subprocess.run(list(map(str, command)), cwd=build,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    text=True, timeout=timeout)
            log.write(result.stdout); log.flush()
            if result.returncode:
                print(result.stdout[-12000:])
                raise SystemExit(f'Failed ({result.returncode}); details: {log_path}')
            return result.stdout
        flags = ['-O2', '-Wall', '-Wextra', '-DSNN_TEST', f'-DSNN_IMPL={args.impl}']
        if args.impl in (1, 2):
            flags.append(f'-DSNN_SIMD_HYBRID={int(hybrid_simd)}')
        if args.profile:
            flags.append('-DSNN_PROFILE=1')
        if args.batch_simd:
            flags.append('-DSNN_SIMD_BATCHED=1')
        if args.dataset == 'nmnist':
            flags.append('-DSNN_RECORDED_TEST=1')
        sources = [src / 'test_main.c', src / 'snn.c']
        if args.target == 'host':
            cc = shutil.which('cc')
            if not cc: raise SystemExit('Host C compiler not found')
            run([cc, *flags, *sources, '-o', 'snn_test'], 'Compiling host tests...')
            output = run([build / 'snn_test'], 'Running host tests...')
        else:
            gcc = os.environ.get('RISCV_GCC') or shutil.which('riscv-none-elf-gcc')
            if not gcc:
                candidates = sorted((Path.home()/'riscv-snn-tools').glob('xpack-riscv-none-elf-gcc-*/bin/riscv-none-elf-gcc'))
                if candidates: gcc = str(candidates[-1])
            if not gcc: raise SystemExit('Set RISCV_GCC to your RISC-V compiler executable')
            gcc = str(Path(gcc).resolve())
            prefix = gcc.removesuffix('gcc')
            verilator = shutil.which('verilator')
            if not verilator: raise SystemExit('Verilator not found on PATH')
            march = 'rv32imc_zicsr_xcvsimd' if args.impl in (1, 2) else 'rv32imc_zicsr'
            print(f'Core: COREV_PULP={int(corev_pulp)}, ISA={march}', flush=True)
            run([gcc, *flags, f'-march={march}', '-mabi=ilp32', '-g',
                 '-ffreestanding', '-fno-builtin', '-nostdlib', '-ffunction-sections',
                 '-fdata-sections', '-Wl,--gc-sections,--build-id=none',
                 '-T', sim/'link.ld', build/'project/Simulation/hello_world/start.S',
                 *sources, sim/'runtime.c', '-lgcc', '-o', 'snn.elf'],
                'Compiling SNN tests for RV32IMC...')
            disassembly = run([prefix+'objdump', '-d', 'snn.elf'], 'Inspecting RISC-V instructions...')
            dis_path = HERE / f'last_core_{args.impl}{suffix}.dis'
            dis_path.write_text(disassembly)
            if args.impl == 1:
                for mnemonic in ('cv.add.h', 'cv.sll.sci.h', 'cv.sra.sci.h'):
                    count = len(re.findall(r'\b'+re.escape(mnemonic)+r'\b', disassembly))
                    if not count:
                        raise SystemExit(f'Missing required SIMD instruction: {mnemonic}')
                    print(f'Verified {mnemonic}: {count} static instructions', flush=True)
            if args.impl == 2:
                for mnemonic in ('cv.add.h', 'cv.sll.sci.h', 'cv.sra.sci.h'):
                    if re.search(r'\b'+re.escape(mnemonic)+r'\b', disassembly):
                        raise SystemExit(f'Unexpected ordinary SIMD in the custom build: {mnemonic}')
                print('Verified custom build has no ordinary SIMD accumulation instructions', flush=True)
                # An unmodified objdump may label our instruction as an existing
                # PULP mnemonic. Check its actual R-type encoding, not that label.
                words = [int(word, 16) for word in re.findall(
                    r'^\s*[0-9a-f]+:\s+([0-9a-f]{8})\s', disassembly, re.MULTILINE)]
                for funct7 in (0, 1):
                    count = sum((word & 0xfe00707f) ==
                                ((funct7 << 25) | (5 << 12) | 0x2b) for word in words)
                    if not count:
                        raise SystemExit(f'Missing custom instruction with funct7={funct7}')
                    print(f'Verified custom widen/add funct7={funct7}: {count} static instructions', flush=True)
            print(run([prefix+'size', 'snn.elf'], 'Checking firmware size...'), end='')
            run([prefix+'objcopy', '-O', 'verilog', 'snn.elf', 'snn.hex'], 'Generating RAM image...')
            rtl = build/'project/cv32e40p/rtl'
            lines = []
            for line in (PROJECT/'cv32e40p/cv32e40p_manifest.flist').read_text().splitlines():
                line = line.strip()
                if not line or line.startswith('//'): continue
                if line.endswith(('cv32e40p_tb_wrapper.sv', 'cv32e40p_tracer_pkg.sv')): continue
                lines.append(line.replace('${DESIGN_RTL_DIR}', str(rtl)))
            (build/'rtl.f').write_text('\n'.join(lines)+'\n')
            run([verilator, '--binary', '--timing', '--top-module', 'tb', '-Wno-fatal',
                 f'-GCOREV_PULP={int(corev_pulp)}',
                 f'-GMAX_CYCLES={200000000 if args.dataset == "nmnist" else 50000000}',
                 '-j', '4', '--Mdir', 'obj_dir', '-f', 'rtl.f', sim/'tb.sv'],
                'Building local CV32E40P simulation...')
            output = run([build/'obj_dir/Vtb', '+firmware=snn.hex'], 'Running SNN tests on CV32E40P...')
            if 'RTL PASS: program exited with code 0' not in output:
                raise SystemExit('Simulation ended without a successful software exit')
        print(output, end='')
        if 'SNN TEST PASS' not in output or 'SNN TEST FAIL' in output:
            raise SystemExit('Missing SNN success result')
        match = re.search(r'TOTAL: (\d+) / (\d+) passed', output)
        expected = 344 if args.dataset == 'synthetic' else 712
        if args.profile and args.impl == 2:
            expected += 2
        if not match or int(match[1]) != expected or int(match[2]) != expected:
            raise SystemExit(
                f'Unexpected check count: {match.groups() if match else None}, '
                f'expected {expected}/{expected}')
        if args.dataset == 'nmnist':
            match = re.search(r'Recorded classification correct: (\d+) / (\d+)',
                              output)
            if not match or int(match[1]) != int(match[2]):
                raise SystemExit(
                    'Recorded classification did not match every sample: '
                    f'{match.groups() if match else None}')
    print(f'Log: {log_path}')

if __name__ == '__main__':
    main()

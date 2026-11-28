#!/usr/bin/env python3
"""Run focused custom-instruction decoder and ALU tests with Verilator."""
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]


def main():
    verilator = shutil.which('verilator')
    if not verilator:
        raise SystemExit('Verilator is required')
    log_path = HERE / 'last_custom_instructions.log'
    with tempfile.TemporaryDirectory(prefix='cv32-custom-', dir='/tmp') as tmp:
        build = Path(tmp)
        # Keep spaces out of paths used by generated Makefiles.
        (build / 'project').symlink_to(PROJECT, target_is_directory=True)
        rtl = build / 'project/cv32e40p/rtl'
        sources = [rtl / 'include' / name for name in (
            'cv32e40p_apu_core_pkg.sv', 'cv32e40p_fpu_pkg.sv', 'cv32e40p_pkg.sv')]
        sources += [rtl / name for name in (
            'cv32e40p_decoder.sv', 'cv32e40p_alu.sv', 'cv32e40p_alu_div.sv',
            'cv32e40p_ff_one.sv', 'cv32e40p_popcnt.sv')]
        commands = [
            [verilator, '--binary', '--timing', '--top-module', 'custom_instructions_tb',
             '-Wno-fatal', '-Wno-PINMISSING', '-j', '4', '--Mdir', 'obj_dir',
             *sources, build / 'project/Simulation/snn/custom_instructions_tb.sv'],
            [build / 'obj_dir/Vcustom_instructions_tb'],
        ]
        with log_path.open('w') as log:
            for command in commands:
                result = subprocess.run(list(map(str, command)), cwd=build,
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                        text=True, timeout=180)
                log.write(result.stdout)
                log.flush()
                if result.returncode:
                    print(result.stdout[-12000:])
                    raise SystemExit(f'Failed; see {log_path}')
            print(result.stdout, end='')
    print(f'Log: {log_path}')


if __name__ == '__main__':
    main()

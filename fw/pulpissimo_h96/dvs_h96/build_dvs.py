#!/usr/bin/env python3
import os
import shutil
import subprocess
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent

DIR = Path(os.environ.get("PULP_DVS_DIR", SCRIPT_DIR))
CRT0 = Path(os.environ.get("PULP_CRT0", DIR / "crt0.S"))


def fail(message):
    print(f"build_dvs.py: {message}", file=sys.stderr)
    raise SystemExit(1)


gcc_env = os.environ.get("RISCV_GCC")
if gcc_env:
    GCC = Path(gcc_env)
else:
    found = shutil.which("riscv32-corev-elf-gcc")
    if not found:
        fail(
            "no RISC-V GCC found. Set RISCV_GCC to the riscv32-corev-elf-gcc "
            "binary, or put it on PATH."
        )
    GCC = Path(found)

if not GCC.exists():
    fail(f"RISC-V GCC not found at {GCC}. Set RISCV_GCC to the compiler binary.")
OBJCOPY = Path(os.environ.get("RISCV_OBJCOPY", GCC.with_name(GCC.name.replace("gcc", "objcopy"))))
SIZE = Path(os.environ.get("RISCV_SIZE", GCC.with_name(GCC.name.replace("gcc", "size"))))

if not DIR.is_dir():
    fail(f"DVS source directory not found: {DIR}. Set PULP_DVS_DIR to its location.")
for name in ("link.ld", "dvs_main.c", "snn_params_l2.h"):
    if not (DIR / name).is_file():
        fail(f"required file missing: {DIR / name}. Set PULP_DVS_DIR to the tree that contains it.")
if not CRT0.is_file():
    fail(f"crt0.S not found at {CRT0}. Set PULP_CRT0 to its location.")

if CRT0.resolve() != (DIR / "crt0.S").resolve():
    shutil.copy2(CRT0, DIR / "crt0.S")

subprocess.run([
    str(GCC), "-O2", "-march=rv32imc_zicsr", "-mabi=ilp32",
    "-ffreestanding", "-fno-builtin", "-nostdlib",
    "-T", "link.ld", "crt0.S", "dvs_main.c", "-o", "dvs_h96.elf",
    "-lgcc",
], cwd=DIR, check=True)
subprocess.run([str(OBJCOPY), "-O", "srec", "dvs_h96.elf", "dvs_h96.s19"], cwd=DIR, check=True)
subprocess.run([str(SIZE), "-A", "dvs_h96.elf"], cwd=DIR, check=True)
print("Built:", DIR / "dvs_h96.s19")

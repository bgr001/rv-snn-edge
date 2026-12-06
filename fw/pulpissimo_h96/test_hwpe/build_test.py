#!/usr/bin/env python3
import os
import shutil
import sys
from pathlib import Path
import subprocess

DIR = Path(os.environ.get("PULP_HWPE_TEST_DIR", Path(__file__).resolve().parent))


def fail(message):
    print(f"build_test.py: {message}", file=sys.stderr)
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
    fail(f"HWPE test directory not found: {DIR}. Set PULP_HWPE_TEST_DIR to its location.")
for name in ("link.ld", "crt0.S", "test_hwpe.c"):
    if not (DIR / name).is_file():
        fail(f"required file missing: {DIR / name}. Set PULP_HWPE_TEST_DIR to the tree that contains it.")

subprocess.run([
    str(GCC), "-O2", "-march=rv32imc_zicsr", "-mabi=ilp32",
    "-ffreestanding", "-fno-builtin", "-nostdlib",
    "-T", "link.ld", "crt0.S", "test_hwpe.c", "-o", "test_hwpe.elf",
    "-lgcc",
], cwd=DIR, check=True)
subprocess.run([str(OBJCOPY), "-O", "srec", "test_hwpe.elf", "test_hwpe.s19"], cwd=DIR, check=True)
subprocess.run([str(SIZE), "test_hwpe.elf"], cwd=DIR, check=True)
print("Built:", DIR / "test_hwpe.s19")

#!/usr/bin/env python3
from pathlib import Path
import shutil
import subprocess

DIR = Path("/Users/kaankarabiyik/.gemini/antigravity/brain/3e7f19bd-151f-4597-a4dd-6f02eb899817/scratch/pulp_dvs_h96")
CRT0 = Path("/Users/kaankarabiyik/.gemini/antigravity/brain/3e7f19bd-151f-4597-a4dd-6f02eb899817/scratch/pulp_hwpe_test/crt0.S")
GCC = Path.home() / "riscv-snn-tools/corev-20240530/corev-openhw-gcc-macos-20240530/bin/riscv32-corev-elf-gcc"
OBJCOPY = GCC.with_name("riscv32-corev-elf-objcopy")
SIZE = GCC.with_name("riscv32-corev-elf-size")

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

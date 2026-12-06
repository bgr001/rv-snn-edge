#!/usr/bin/env python3
from pathlib import Path
import subprocess

DIR = Path("/Users/kaankarabiyik/.gemini/antigravity/brain/3e7f19bd-151f-4597-a4dd-6f02eb899817/scratch/pulp_hwpe_test")
GCC = Path.home() / "riscv-snn-tools/corev-20240530/corev-openhw-gcc-macos-20240530/bin/riscv32-corev-elf-gcc"
OBJCOPY = GCC.with_name("riscv32-corev-elf-objcopy")
SIZE = GCC.with_name("riscv32-corev-elf-size")

subprocess.run([
    str(GCC), "-O2", "-march=rv32imc_zicsr", "-mabi=ilp32",
    "-ffreestanding", "-fno-builtin", "-nostdlib",
    "-T", "link.ld", "crt0.S", "test_hwpe.c", "-o", "test_hwpe.elf",
    "-lgcc",
], cwd=DIR, check=True)
subprocess.run([str(OBJCOPY), "-O", "srec", "test_hwpe.elf", "test_hwpe.s19"], cwd=DIR, check=True)
subprocess.run([str(SIZE), "test_hwpe.elf"], cwd=DIR, check=True)
print("Built:", DIR / "test_hwpe.s19")

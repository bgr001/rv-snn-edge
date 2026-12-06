#!/usr/bin/env python3
import os
import shutil
import subprocess
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = Path(__file__).resolve().parents[3]

WORK = Path(os.environ.get("PULP_VERILATOR_WORK", REPO_ROOT / "build" / "pulp_verilator"))
PULP_LINK = Path(os.environ.get("PULP_ROOT", REPO_ROOT / "pulpissimo"))
PULP_REAL = os.environ.get("PULP_REAL_ROOT", str(PULP_LINK))
HEX_DIR = WORK / "hex"


def fail(message):
    print(f"build_and_run.py: {message}", file=sys.stderr)
    raise SystemExit(1)


if not (PULP_LINK / "hw").is_dir():
    fail(
        f"PULPissimo tree not found at {PULP_LINK}. Set PULP_ROOT to an upstream "
        "checkout (the checked-in overlay alone is not buildable)."
    )

bender_env = os.environ.get("BENDER")
if bender_env:
    BENDER = Path(bender_env)
else:
    found = shutil.which("bender")
    if not found:
        fail("no Bender found. Set BENDER to the bender binary or put it on PATH.")
    BENDER = Path(found)

if not BENDER.exists():
    fail(f"Bender not found at {BENDER}. Set BENDER to the bender binary.")

HEX_DIR.mkdir(parents=True, exist_ok=True)
args = [a for a in sys.argv[1:] if not a.startswith(("--", "+"))]
if args:
    SREC = Path(args[0])
elif os.environ.get("PULP_SREC"):
    SREC = Path(os.environ["PULP_SREC"])
else:
    fail(
        "no input SREC given. Pass one as the first argument or set PULP_SREC "
        "to the .s19 file to load."
    )
if not SREC.is_file():
    fail(f"SREC not found: {SREC}. Pass an existing .s19 as the first argument or set PULP_SREC.")

RUN_ONLY = "--run-only" in sys.argv
cycle_args = [a for a in sys.argv[1:] if a.startswith(("--max-cycles=", "+max_cycles="))]
if cycle_args:
    max_cycles = cycle_args[-1].split("=", 1)[1]
else:
    max_cycles = "2000000"

def srec_to_bank_hex(srec_path: Path, out_dir: Path):
    mem = {}
    for raw in srec_path.read_text().splitlines():
        line = raw.strip()
        if not line.startswith("S3"):
            continue
        count = int(line[2:4], 16)
        addr = int(line[4:12], 16)
        data_hex = line[12:12 + (count - 5) * 2]
        for i in range(0, len(data_hex), 2):
            mem[addr + i // 2] = int(data_hex[i:i+2], 16)

    def read_word(base):
        w = 0
        for b in range(4):
            w |= (mem.get(base + b, 0) << (8 * b))
        return w

    def write_bank(path, words):
        with path.open("w") as f:
            for w in words:
                f.write(f"{w:08x}\n")

    pri0 = [read_word(0x1C000000 + i * 4) for i in range(8192)]
    pri1 = [read_word(0x1C008000 + i * 4) for i in range(8192)]
    intl = [[read_word(0x1C010000 + (i * 4 + bank) * 4) for i in range(16384)] for bank in range(4)]

    write_bank(out_dir / "pri0.hex", pri0)
    write_bank(out_dir / "pri1.hex", pri1)
    for b in range(4):
        write_bank(out_dir / f"intl{b}.hex", intl[b])
    print(f"[verilator] Wrote 6 L2 bank hex files from {srec_path} ({len(mem)} bytes)", flush=True)

srec_to_bank_hex(SREC, HEX_DIR)

# Generate Bender file list for rtl + verilator
res = subprocess.run(
    [str(BENDER), "-d", str(PULP_LINK), "--local", "script", "verilator", "-t", "rtl", "-t", "verilator"],
    capture_output=True, text=True, check=True
)

incdirs = [f"{PULP_LINK}/hw/includes"]
defines = ["PULP_SIM"]
files = []
seen_inc = set(incdirs)
seen_def = set(defines)
seen_f = set()

for raw in res.stdout.splitlines():
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    line = line.replace(PULP_REAL, str(PULP_LINK))
    if line.startswith("+incdir+"):
        d = line[len("+incdir+"):]
        if d not in seen_inc:
            seen_inc.add(d)
            incdirs.append(d)
    elif line.startswith("+define+"):
        d = line[len("+define+"):]
        # Skip TARGET_SYNTHESIS/TRACE_EXECUTION so behavioral SRAMs/stdout stay enabled cleanly
        if d in ("TARGET_SYNTHESIS", "TRACE_EXECUTION"):
            continue
        if d not in seen_def:
            seen_def.add(d)
            defines.append(d)
    else:
        if line.endswith((".vhd", ".vhdl")):
            continue
        # Skip top-level pulpissimo/padframe/fll files not needed for soc_domain
        if any(tok in line for tok in ("pulpissimo.sv", "padframe", "generic_fll", "apb_fll_if")):
            continue
        if line not in seen_f and Path(line).exists():
            seen_f.add(line)
            files.append(line)

extra_files = [
    f"{PULP_LINK}/hw/vendored_ips/gpio/src/gpio_input_stage.sv",
    f"{PULP_LINK}/hw/custom_ips/pulp_soc/rtl/components/tb_fs_handler.sv",
]
for p in extra_files:
    if p not in seen_f and Path(p).exists():
        seen_f.add(p)
        files.append(p)

flist = WORK / "soc.f"
with flist.open("w") as f:
    for d in incdirs:
        f.write(f"+incdir+{d}\n")
    for d in defines:
        f.write(f"+define+{d}\n")
    for p in files:
        f.write(f"{p}\n")
    f.write(f"{SCRIPT_DIR / 'tb_soc_verilator.sv'}\n")

print(f"[verilator] Generated {flist}: {len(files)} RTL files, {len(incdirs)} incdirs, defines={defines}", flush=True)

if not RUN_ONLY:
    vcmd = [
        "verilator", "--cc", "--exe", "--build", "-j", "8",
        "--Mdir", str(WORK / "obj_soc"),
        "--top-module", "tb_soc_verilator",
        "-Wno-fatal", "--timing",
        "-CFLAGS", "-O2",
        "-f", str(flist),
        str(SCRIPT_DIR / "tb_soc_verilator.cpp"),
    ]
    print("[verilator] Building Vtb_soc_verilator...", flush=True)
    subprocess.run(vcmd, check=True)

print(f"[verilator] Running PULPissimo soc_domain ({SREC.name})...", flush=True)
subprocess.run([str(WORK / "obj_soc/Vtb_soc_verilator"), f"+HEX_DIR={HEX_DIR}", f"+max_cycles={max_cycles}"], check=True)

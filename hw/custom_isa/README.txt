CUSTOM SIMD IMPLEMENTATION - 13 November 2026

This package contains the actual changed RTL and software, testbenches,
required input fixtures, current report, and the evidence for its results.
The custom implementation uses custom instructions in BOTH direct and batched
accumulation. It is not the superseded mixed ordinary-SIMD/custom-batch version.

READ FIRST
  Reports/Current/SNN_Custom_vs_SIMD_Report.pdf
  Reports/Current/CUSTOM_INSTRUCTIONS.md

CHANGED IMPLEMENTATION
  cv32e40p/rtl/include/cv32e40p_pkg.sv: new internal ALU operation values.
  cv32e40p/rtl/cv32e40p_decoder.sv: CUSTOM_1 decode and lane-mode controls.
  cv32e40p/rtl/cv32e40p_alu.sv: weight selection, extension, shared adder, saturation.
  sw/snn.c: custom instructions, safe direct path and batching.
  sw/snn.h: implementation configuration.
  sw/run_tests.py: builds, encoding verification, and RTL runs.
  sw/test_main.c: arithmetic, network, routing, and cycle checks.
  Simulation/snn/custom_instructions_tb.sv: focused decoder-to-ALU checks.
  Simulation/snn/test_custom_instructions.py: focused test runner.

Changes/RTL_changes.patch shows exactly what changed in the core. The full
versions of the three changed RTL files are also included above. Unchanged
processor RTL is obtained from the base checkout described below.

REQUIRED BASE AND TOOLS
  Repository: https://github.com/openhwgroup/cv32e40p.git
  Base commit: b353438ff469c030c89f6804f3b24a2852880e8b
  Tested RTL simulator: Verilator 5.054.
  Tested compiler: xPack RISC-V GCC 15.2.0-1, supporting rv32imc_zicsr_xcvsimd.
  Python 3; set RISCV_GCC to the compiler executable if it is not found.

Use an existing project with that core, or clone the core into a new workspace
as workspace/cv32e40p and check out the commit above. Then copy the package's
cv32e40p, Simulation, and sw folders over that workspace,
preserving the paths and replacing the three changed core files. Alternatively,
apply Changes/RTL_changes.patch inside the clean base core checkout instead of
copying the three RTL files. Do not apply both methods to the same files.

RUN FROM THE WORKSPACE ROOT
  python3 Simulation/snn/test_custom_instructions.py
  python3 sw/run_tests.py --target core --impl 1 --dataset nmnist
  python3 sw/run_tests.py --target core --impl 2 --dataset nmnist
  python3 sw/run_tests.py --target core --impl 1
  python3 sw/run_tests.py --target core --impl 2

Add --profile to a separate implementation-2 run for routing checks and path
counts. Do not compare its instrumented cycle totals with unprofiled totals.

EVENT AND LANE CHECKS
The N-MNIST runtime rejects an event whose 6-bit x or y field falls outside the
34 by 34 grid before it computes a bitmap or weight index, because 34 is not a
power of two and a mask cannot bound a 6-bit field. The recorded harness compares
all twelve stored V2 lanes, including the two padded output slots, and keeps the
counters at the ten real classes. The step gap uses plain unsigned 32-bit
subtraction, which stays correct when a 32-bit counter wraps.

INPUTS AND SUPPORT FILES
The included weights, test-vector headers, exporters, startup, linker script,
runtime, and full-core testbench are required by those commands. The ten small
N-MNIST recordings and their original manifest.json are required by the recorded
input exporter. That JSON is an input index, not an extra generated report.
No training checkpoint, training code, downloaded dataset archive, generated
build directory, toolchain binary, or unrelated historical report is included.

RESULTS
  Recorded ordinary SIMD: 11,015,151 cycles; custom SIMD: 9,508,411 cycles.
  Synthetic ordinary SIMD: 4,433,139 cycles; custom SIMD: 3,745,444 cycles.
  Recorded checks: 712/712 each. Synthetic checks: 344/344 each.
  Custom diagnostic checks: 714/714 recorded and 346/346 synthetic.
  Focused decoder/ALU checks: 20,759 passed.

Results/ contains the four timed logs, two separate custom diagnostic logs,
focused RTL test log, and recorded baseline/custom disassembly. These are copies
of the source-workspace evidence referenced by the report. All figures are RTL
simulation results; FPGA timing, area, and power have not been measured.

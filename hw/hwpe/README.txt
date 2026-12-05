HWPE implementation and CPU integration
16 November 2026

Contents
- cv32e40p/rtl/hwpe.sv: neuron engine with rounded Q15 decay and state MMIO.
- cv32e40p/: only the CPU RTL dependencies compiled by the matched test system,
  including the custom-instruction ALU/decoder/package and required build list.
- sw/snn_hwpe.c: actual CPU MMIO offload driver.
- sw/snn.c: fastest tiled custom software comparison baseline.
- sw/: shared API, original test program, exported weights and both synthetic
  and recorded-digit vectors. No data download is required.
- Simulation/: shared CPU/HWPE testbench, runner, linker, runtime and startup.

No full upstream checkout is required for this included FPU-disabled test.
The processor sources are based on CV32E40P commit
b353438ff469c030c89f6804f3b24a2852880e8b, including our custom instructions.
The original processor license is included at cv32e40p/LICENSE.

Requirements
Python 3, Verilator (tested with 5.054), make, a C++ compiler, and CORE-V GCC
supporting rv32imc_zicsr_xcvsimd_xcvmem_xcvhwlp (tested with GCC 14.1.0).
The toolchain and simulator are external dependencies, not bundled binaries.

Run from this extracted folder
Quick synthetic comparison:
  python3 Simulation/snn_hwpe/run.py --datasets synthetic --profiles off --latencies 1

Full matched checks and profiling on both datasets and memory latencies:
  python3 Simulation/snn_hwpe/run.py

The runner looks for RISCV_GCC first. Without it, the runner searches PATH for
riscv32-corev-elf-gcc and riscv-none-elf-gcc. When neither is available it exits
with a message that names RISCV_GCC, so the failure is not a traceback.
Use --build-dir to choose a temporary build directory without spaces.
The default build directory is created under the system temporary directory.
Use --results to choose the output directory; otherwise new logs/results are
created under Reports/Results/HWPE_Integrated_2026-11-16 inside this folder.

The software variant is the custom-ISA hybrid built with SNN_IMPL=2 and
SNN_SIMD_HYBRID=1, not the scalar C reference. The runner prints this baseline
when it starts, puts a baseline field in every summary row, and records the same
description at the top level of summary.json.

Expected one-cycle unprofiled results
  Synthetic: software 1,676,288 / CPU+HWPE 529,729 cycles; both 344/344 checks.
  N-MNIST: software 4,878,710 / CPU+HWPE 1,616,351 cycles; both 712/712 checks
  and 10/10 selected labels correct.
The full command also reruns both variants with three-cycle RAM responses and
separate phase profiling. Profile totals are diagnostic, not headline timings.

Integration facts
This is a standalone CV32E40P+HWPE test system, not PULPissimo or an FPGA design.
The timer includes CPU input filtering, job-register writes, trigger, polling,
required counter readback and bitmap clearing. State initialization and voltage
reads solely for assertions are outside that interval.
The testbench sets WEIGHTS_0213=1 to consume the supplied packed weights directly;
the engine's default setting is natural 0,1,2,3 order. Neuron state is held inside
the engine. MMIO is at 0x30000000; use full-word peripheral accesses. The replay
uses 64 hidden neurons and 10 trained classes, with the additional output slots
zero-padded. Partial-byte peripheral writes remain outside scope.

The N-MNIST event fields are 6 bits wide, so the driver rejects an event whose x
or y value falls outside the 34 by 34 grid before it computes a bitmap or weight
index. The grid size is not a power of two, so a mask cannot replace that range
check. The recorded harness compares all twelve stored V2 lanes, including the
two padded output slots, and counts only the ten real classes. The LIF component
test saturates its sum to the signed 16-bit range before writing the voltage
register, matching the software reference. The step gap is a plain unsigned
32-bit subtraction, which stays correct when a 32-bit counter wraps.

Package intentionally excludes reports, old snapshots, raw recordings, build
products, logs, disassemblies, JSON/CSV files and unrelated project documents.

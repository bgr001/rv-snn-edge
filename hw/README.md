# Collaborator hardware drops

This directory contains byte-identical copies of the four implementation drops
received from the collaborator. The originals live outside this repository in
the local `imps` directory and must remain untouched. Nothing here has been
edited for DVS yet.

| Directory | Original drop | What it contains |
|---|---|---|
| custom_instruction_2026-11-13 | SNN CUSTOM INSTRUCTION REPORT AND CODES, Custom_SIMD_Implementation_2026-11-13 | CV32E40P decoder, ALU and package changes for snn.acc.lo and snn.acc.hi, the RTL patch, software harness, vectors and focused testbench |
| simd_2026-11-12 | SNN SIMD version, SIMD_Runs_2026-11-12 | Stock PULP SIMD software path, harness, testbench and result logs |
| sw_baseline_2026-11-11 | snn software baseline | Plain C baseline software, report and result logs |
| hwpe_2026-11-16 | HWPE_Implementation_2026-11-16 | hwpe.sv neuron engine, CV32E40P RTL dependencies, CPU MMIO driver, simulation files and N-MNIST vectors |

All four are N-MNIST h64 shaped. They use 2,312 inputs, 34 by 34 event indices,
64 hidden neurons and 10 output classes plus padding. The DVS adaptation work
will live in separate files, so these originals can be used as evidence.

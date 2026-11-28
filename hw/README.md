# Hardware implementations

This directory contains the CV32E40P SNN implementations used for core-level
validation.

| Directory | Contents | Role |
|---|---|---|
| sw_baseline | Plain C SNN, snn.c, snn.h, harness, report and result logs | Scalar reference implementation |
| simd | Stock PULP SIMD software path, hybrid dispatcher, harness, report and logs | SIMD baseline, about 3.06 times faster than scalar |
| custom_isa | Modified decoder, ALU and package, RTL patch, software, vectors and focused testbench | Custom accumulate instructions snn.acc.lo and snn.acc.hi |
| hwpe | hwpe.sv, CPU MMIO driver, RTL dependencies, simulation files and N-MNIST vectors | Dedicated neuron engine with job control and TCDM ports |

All four use the N-MNIST h64 configuration: 2,312 inputs, a 34 by 34 event
grid, 64 hidden neurons and 10 output classes plus one padded slot. DVS
adaptation requires new event indexing and dimension parameters.

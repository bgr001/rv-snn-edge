# Collaborator hardware implementations

These are byte-identical copies of the four implementation drops received from
the collaborator. The originals live outside this repository in the local
`imps` directory and must remain untouched. Nothing here has been edited for
DVS. Directory names describe the role of each drop; provenance and original
dates are recorded in the table below.

| Directory | Original drop date | Role | Why we keep it |
|---|---|---|---|
| sw_baseline | 11 November 2026 | Plain C scalar SNN on unmodified CV32E40P | Establishes the software performance floor and the earliest snn.c and snn.h versions |
| simd | 12 November 2026 | Stock PULP SIMD software path with the hybrid dispatcher | Shows the 3.06 times speedup over scalar without any new instruction, and the software baseline for the custom path |
| custom_isa | 13 November 2026 | CV32E40P custom instructions snn.acc.lo and snn.acc.hi | The current ISA extension, with RTL patch, harness, vectors and focused testbench |
| hwpe | 16 November 2026 | HWPE neuron engine with MMIO job control and TCDM ports | The current accelerator path and its CPU driver |

All four are N-MNIST h64 shaped. They use 2,312 inputs, 34 by 34 event indices,
64 hidden neurons and 10 output classes plus one padded slot. The DVS
adaptation will be written as new files, so these drops remain usable as
evidence. The zipped archives and `.DS_Store` files from the original drops are
not copied here. Result logs are kept because they are the evidence behind the
cycle counts in the collaborator reports.

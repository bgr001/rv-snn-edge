# Int32 membrane hardware

This directory contains a modified HWPE engine with a signed 32-bit membrane
datapath.

| Change | Detail |
|---|---|
| State width | `V1_q`, `V2_q`, `V1_d` and `V2_d` are signed 32-bit |
| Decay | Q15 beta configuration is shifted into Q31; accumulation uses 64-bit intermediates and rounds at bit 31 |
| Clamp | Fire logic clamps to signed 32-bit limits before threshold comparison |
| Threshold | Existing signed 16-bit threshold registers remain, sign-extended for comparison |
| MMIO | Voltage readback and initialization use full 32-bit words |

The patch file shows the exact edits against the HWPE RTL in
`../cv32e40p/rtl/hwpe.sv`. The custom instruction path uses 16-bit lanes; the
32-bit membrane path uses the HWPE engine or the plain-C runtime.

Synthesis, timing, area and power still require Vivado with the target part and
constraints. No hardware verification is claimed here.

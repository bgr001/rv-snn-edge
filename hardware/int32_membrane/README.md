# Int32 membrane hardware

`hwpe_int32.sv` is a modified copy of the HWPE engine with a 32-bit membrane
datapath. It is kept separate from the original evidence copy under `hw/`.

| Change | Detail |
|---|---|
| State width | `V1_q`, `V2_q`, `V1_d` and `V2_d` are signed 32-bit |
| Decay | Q15 beta configuration is shifted into Q31; accumulation uses 64-bit intermediates and rounds at bit 31 |
| Clamp | Fire logic clamps to signed 32-bit limits before threshold comparison |
| Threshold | Existing signed 16-bit threshold registers remain, sign-extended for comparison |
| MMIO | Voltage readback and initialization use full 32-bit words |

The patch file shows the exact edits against the original HWPE. The custom
instruction path remains a 16-bit-lane datapath; with a 32-bit membrane, the
HWPE engine or the plain-C path must be used unless the instruction is redesigned
to move two 32-bit lanes per result.

Synthesis, timing, area and power still require Vivado with the target part and
constraints. No hardware verification is claimed here.

Simulation results are in `TESTS.md`.

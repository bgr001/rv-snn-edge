# Int32 membrane hardware

This directory contains a modified HWPE engine with a signed 32-bit membrane
datapath.

| Change | Detail |
|---|---|
| State width | `V1_q` and `V2_q` are signed 32-bit; `V1_d`, `V2_d` and the per-step accumulators are signed 36-bit |
| Decay | Q15 beta configuration is shifted into Q31 with a 33-bit signed operand; accumulation uses 64-bit intermediates and rounds at bit 31 |
| Clamp | FIRE clamps the 36-bit working value to signed 32-bit limits once before the threshold comparison |
| Threshold | Existing signed 16-bit threshold registers remain, sign-extended for comparison |
| MMIO | Voltage readback and initialization use full 32-bit words |

The datapath keeps the 64-neuron N-MNIST geometry: 64 V1 lanes, 12 V2 lanes, a
W1 stride of 64 and a W2 stride of 12. The h96 DVS vectors in `fw/int32` are
C-only until the datapath is parameterised for another hidden width.

Two semantic differences are disclosed. The spike counter saturates at 255 in
the RTL because `out_cnt_q` is 8 bits, while the C runtime uses a uint16 counter.
The padding output lane 11 is accumulated in both, but the RTL never fires it
while the C runtime fires it and discards the result.

The patch file shows the exact edits against the HWPE RTL in
`../cv32e40p/rtl/hwpe.sv`. The custom instruction path uses 16-bit lanes; the
32-bit membrane path uses the HWPE engine or the plain-C runtime.

Synthesis, timing, area and power still require Vivado with the target part and
constraints. No hardware verification is claimed here.

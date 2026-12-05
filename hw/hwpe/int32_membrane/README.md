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

The output counter saturates at 255 in the RTL because `out_cnt_q` is 8 bits.
The C runtime and the vector exporter apply the same limit, so the replay
vectors and the hardware agree at the top of the counter range. One semantic
difference remains. The padding output lane 11 is accumulated in both, but the
RTL never fires it while the C runtime fires it and discards the result.

The patch file shows the exact edits against the HWPE RTL in
`../cv32e40p/rtl/hwpe.sv`. The custom instruction path uses 16-bit lanes; the
32-bit membrane path uses the HWPE engine or the plain-C runtime.

The four-port TCDM weight path is exercised by `tb_weights.sv`. The bench serves
the spike list and both weight layers through the real request and response
interface, checks every committed hidden and output voltage, covers firing and
non-firing neurons, and runs the engine in both `WEIGHTS_0213` byte orders. It
also drives an accumulation sum past the positive signed 32-bit limit and checks
a single saturation. Four phases run in each instance, separated by a reset. The
later phases prove output counter saturation at 255 over 256 firing steps, a
19-entry spike list that forces two full fetch batches and one short batch with
a sentinel row after the list, and negative saturation from weight accumulation
against a lane preloaded near `INT32_MIN`. Only the h96 geometry remains
uncovered by the directed tests. The three testbenches and the C replay test
pass.

Synthesis, timing, area and power still require Vivado with the target part and
constraints. No hardware verification is claimed here.

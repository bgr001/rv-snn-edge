# Int32 C runtime

This directory contains a 32-bit membrane variant of the C inference runtime.
It is compiled in plain-C mode only and checked against DVS vectors generated
with the same 32-bit integer semantics.

| File | Role |
|---|---|
| snn_int32.h | State structure with signed 32-bit hidden and output voltages |
| snn_int32.c | Q31 decay, int32 clamp, accumulate and fire |
| snn_dvs_vectors_int32.h | Generated DVS vectors with 32-bit expected states |
| test_main_int32.c | Replay and exact state comparison |
| snn_params.h | Shipped h96 quantized weights and constants |

The runtime uses the sensor-native event index `p*1024 + y*32 + x`. It is a
verification path, not a claim about the current hardware datapath. The modified
HWPE with 32-bit state is in `hw/hwpe/int32_membrane/`.

The replay checks every hidden voltage, every output voltage, every counter and
the prediction at each of 2816 active steps, for 337920 comparisons in total.
The exit status is nonzero when a comparison, the step count invariant or a
directed case fails. Classification also has to reach 11 of 11, so a header that
replays without errors but predicts nothing cannot pass.

The directed cases cover the padding lane, a zero time gap, the `NMAX` decay
boundary, the 255 counter cap and duplicate events inside one step. The padding
case preloads lane 11 above the threshold and requires the value to survive
without a count. The duplicate case feeds one event and three copies of the same
event through the bitmap and requires identical state. The zero gap and `NMAX`
cases separate a missing decay guard from an off-by-four cutoff.

Build and run on a host compiler.

```
cc -O2 -Wall -Wextra -I fw/int32 \
   fw/int32/test_main_int32.c fw/int32/snn_int32.c -o snn_int32_test
./snn_int32_test
```

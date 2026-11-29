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

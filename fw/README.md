# DVS-adapted firmware

Core software files adapted to the pooled DVS input and the shipped h96 model.

| File | Change |
|---|---|
| src/snn.c | Event index changed from 34 by 34 to 32 by 32 for pooled DVS input |
| src/snn_hwpe.c | Same event-index fix in the HWPE MMIO driver |
| src/snn.h | Interface header with 32-word input bitmap for h96 |
| src/test_main.c | Harness for the N-MNIST vectors |
| src/test_main_dvs.c | Harness for the DVS verification vectors |
| src/snn_params.h | Shipped h96 quantized weights and constants |
| int32/ | Int32 runtime with Q31 decay and 32-bit expected states |

The generated DVS verification vectors live in
`vectors/generated/snn_dvs_vectors.h`. The int32 runtime uses the vectors in
`fw/int32/snn_dvs_vectors_int32.h`.

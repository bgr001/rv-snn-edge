# DVS-adapted firmware

This directory holds the DVS-adapted copies of the core software files. The
original N-MNIST implementations are kept unchanged under `hw/`.

| File | Change |
|---|---|
| src/snn.c | Event index changed from 34 by 34 to 32 by 32 for pooled DVS input |
| src/snn_hwpe.c | Same event-index fix in the HWPE MMIO driver |
| src/snn.h | Unchanged interface header |
| src/test_main.c | Unchanged harness, pending DVS vector regeneration |

The generated DVS verification vectors live in
`../vectors/generated/snn_dvs_vectors.h`. Copy that header into the build
directory when compiling `test_main_dvs.c` with `-DSNN_DVS_TEST`.

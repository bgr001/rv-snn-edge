# DVS-adapted firmware

Core software files adapted to the pooled DVS input and the shipped h96 model.

| File | Change |
|---|---|
| src/snn.c | Event index changed from 34 by 34 to 32 by 32 for pooled DVS input, with the 255 counter cap and the padding lane policy |
| src/snn_hwpe.c | Same event-index fix and the int16 LIF clamp in the HWPE MMIO driver |
| src/snn.h | Interface header with a 32-word input bitmap for h96 |
| src/test_main_dvs.c | Replay harness for the DVS verification vectors and compile check for the 16-bit header |
| src/snn_params.h | Shipped h96 quantized weights and constants |
| int32/ | Int32 runtime with Q31 decay and 32-bit expected states |

The generated DVS verification vectors live in
`vectors/generated/snn_dvs_vectors.h`. The int32 runtime uses the vectors in
`fw/int32/snn_dvs_vectors_int32.h`.

The old `src/test_main.c` and `src/snn_testvec.h` files were removed. They built
a 16-bit N-MNIST harness against headers that this directory no longer carries,
and the component vectors they needed were not part of the DVS path. The
supported 16-bit N-MNIST path is `hw/custom_isa/sw`, which carries its own
`test_main.c`, `snn_testvec.h`, `snn_nmnist_vectors.h` and runner.

## Build modes

The DVS replay builds on a host compiler with the generated header on the include
path.

```
cc -O2 -DSNN_TEST -DSNN_DVS_TEST -I fw/src -I vectors/generated \
   fw/src/test_main_dvs.c fw/src/snn.c -o snn_dvs_test
```

Recorded mode compiles against the 16-bit header in `hw/custom_isa/sw`.

```
cc -O2 -DSNN_TEST -DSNN_RECORDED_TEST -I fw/src -I hw/custom_isa/sw \
   fw/src/test_main_dvs.c fw/src/snn.c -o snn_recorded_test
```

The recorded header has 64 hidden lanes and 10 output lanes, while this
directory builds the h96 model with 96 hidden lanes, 12 output slots and 11 real
output lanes. The harness therefore reports a geometry mismatch and exits
nonzero when that binary is run. The build itself is the portability check, and
the supported 16-bit replay is the runner in `hw/custom_isa/sw`.

Both modes share directed checks for a zero time gap, the decay table boundary
at `NMAX`, and the 255 counter cap. A truncated DVS header also fails the step
count invariant in the int32 harness.

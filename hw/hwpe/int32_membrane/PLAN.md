# H96 geometry plan

The int32 engine keeps the N-MNIST geometry: 64 hidden voltage lanes, 12 output lanes, a layer-1 row stride of 64 weights and 4 beats of 16 lanes per row. The shipped DVS model is h96: 96 hidden neurons, a layer-1 stride of 96 and 6 beats of 16. The h96 vectors in `fw/int32` therefore exercise the C runtime only.

## Parameterization

The hidden width, the real output lane count and the padded output lane count become module parameters, and everything else is derived from them: the V1 and V2 array ranges, the mask and spike and counter widths, the MMIO aperture decode, the decay loop bounds, the beat counter limit of `N_HID / 16`, and the layer-1 row address `W1 row base + idx * N_HID + beat * 16 + port * 4`. The layer-2 addressing needs no change because both configurations use a stride of 12. The spike fetch path is independent of the hidden width.

## Instances

The parameterized engine is instantiated twice: one with the h64 configuration for the existing N-MNIST tests and one with the h96 configuration as the DVS target. The h64 test set passes today and must stay green after the refactor.

## Testbench port

`tb_weights.sv` encodes the h64 geometry in its memory layout and its golden model, so it is parameterized the same way, or given an h96 instantiation, and the address aperture, counter, refill and negative phases run at both widths.

## Vector replay

The closing check is a harness that preloads a TCDM memory model with the h96 weight image from `fw/int32/snn_params.h`, streams the recorded `NM_EVENTS` step by step through the engine, and compares every hidden voltage, output voltage and counter against `fw/int32/snn_dvs_vectors_int32.h`. That turns the shipped model's claim from matching the C runtime into matching the hardware. Real DVS steps carry up to 486 active inputs, so the spike buffer refill path runs continuously rather than once.

## Risks

The beat and decay loop counters are where the geometry constants hide, and they are the main source of regressions. The mutation-sensitive testbenches and the vector replay provide the independent golden trace that catches them. Synthesis, timing, area and power remain out of scope until Vivado with the target part and constraints is available.

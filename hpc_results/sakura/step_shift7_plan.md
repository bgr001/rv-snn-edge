# Step-shift 7 screen

This screen tests halving the bin width from 7.8125 ms to 3.90625 ms while
keeping the 2000 ms window. The finer grid gives 512 frames instead of 256.

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

| Arm | Seeds | Timer shift |
|---|---|---|
| Reference | 0, 1, 2 | --step-shift 8, 256 frames |
| Finer bins | 0, 1, 2 | --step-shift 7, 512 frames |

The step-7 cache is built with 1077 train and 264 test files. It records 1021
boundary event drops over 1166 transformed recordings, at most 11 per
recording. This is part of the configuration under test.

Decision rule: all seeds must pass the hardware gate with zero clamps.
Promotion consideration requires mean best validation above 0.7452 and a gain
over the step-8 reference greater than about 4.5 validation points, the
pre-committed three-seed noise band. The test set is scored once at the end of
each run and is never used for selection.

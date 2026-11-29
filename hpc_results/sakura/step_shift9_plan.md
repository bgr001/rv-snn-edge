# Step-shift 9 screen

This is item 2 in to_test.md. It moves from 7.8 ms bins to 15.6 ms bins, giving
128 frames per 2 s window instead of 256. Step shift 7 was previously screened
and not promoted; step shift 9 tests the opposite direction on the time axis.

| Arm | Seeds | Timer shift |
|---|---|---|
| Reference | 0, 1, 2 | --step-shift 8, 256 frames |
| Coarser bins | 0, 1, 2 | --step-shift 9, 128 frames |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

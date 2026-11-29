# Weighted readout screen

This is item 3 in to_test.md. Output spikes are weighted by a linear ramp over
the 2 s window, from 1 divided by the number of frames at the first step to 1 at
the last step. The integer golden model uses the same ramp scaled by 256.

| Arm | Seeds | Readout |
|---|---|---|
| Reference | 0, 1, 2 | full window count |
| Weighted | 0, 1, 2 | --weighted-readout |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. Header export is deferred for the weighted arm.

Local verification: the weighted tiny run completed with integer clock and event
agreement and gate PASS. The default full-data smoke still gives 0.5035 with
max_v 11135.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

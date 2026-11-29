# Final-timestep readout screen

This is item 1 in to_test.md. It tests classification from the final 10 percent
of the 2 s window, compared with the normal accumulated count over the whole
window. The late-half variant was previously level with the reference, so this
shorter window asks whether a more strongly time-local readout helps the
mirror-pair errors.

| Arm | Seeds | Readout |
|---|---|---|
| Reference | 0, 1, 2 | full window count |
| Final | 0, 1, 2 | --final-readout, final 10 percent of frames |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. Header export is deferred for the final-readout arm.

Local verification: a tiny final-readout run completed with integer clock and
event agreement and gate PASS. The default full-data smoke still gives 0.5035
with max_v 11135.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

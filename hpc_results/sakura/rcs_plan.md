# RCS crop voting screen

This is item 4 in to_test.md. Training uses one random contiguous half-window
crop per batch. Evaluation runs two disjoint half-window crops and sums their
output spike counts before the argmax.

| Arm | Seeds | Training and evaluation |
|---|---|---|
| Reference | 0, 1, 2 | full 256-frame training and evaluation |
| RCS | 0, 1, 2 | --rcs, random 128-frame train crop, two-crop test vote |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. Header export is deferred for the RCS arm.

Local verification: the RCS tiny run completed with integer clock and event
agreement and gate PASS. The default full-data smoke still gives 0.5035 with
max_v 11135.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

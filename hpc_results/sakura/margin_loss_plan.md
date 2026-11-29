# Mirror-pair margin loss screen

This is item 6 in to_test.md. The training loss gets an extra term that pushes
the output count of a mirror partner below the true class by at least two counts.
The mirror map covers forward/backward roll and cw/ccw for both arms. The term
has weight 0.5 and is training-only, so the hardware model is unchanged.

| Arm | Seeds | Loss |
|---|---|---|
| Reference | 0, 1, 2 | standard rate loss |
| Margin | 0, 1, 2 | rate loss plus 0.5 times mirror-pair margin |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics. Header export follows the normal dense path.

Local verification: the margin tiny run completed with gate PASS, and the
default smoke still gives 0.5035 with max_v 7932 on the 16-sample subset.

Decision rule: all seeds must pass the hardware gate. Promotion consideration
requires mean best validation above 0.7452 and a gain over the same-batch
reference greater than the pre-committed three-seed noise band, about 4.5
validation points. The test set is scored once at the end of each run and is
never used for selection.

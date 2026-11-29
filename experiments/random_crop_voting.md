# Random Crop Voting

## Plan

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

## Result

This is item 4 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163237.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| RCS | 0 | 0.8182 | 0.6742 | 178/264 | 21034 | PASS |
| RCS | 1 | 0.8252 | 0.7159 | 189/264 | 20426 | PASS |
| RCS | 2 | 0.7762 | 0.6136 | 162/264 | 16146 | PASS |

**Reference means:** best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
RCS means: best validation 0.8065 plus or minus 0.0265, test 66.79 percent plus
or minus 5.14. All gates pass.

**Verdict:** rejected. RCS is 3.0 validation points and 4.0 test points below the
same-batch reference, both inside the pre-committed noise band and pointing the
wrong way. Random half-window training with two-crop voting does not help this
model at this recipe. This closes item 4 in to_test.md.

Raw logs: logs/rcs_0_163237.log through rcs_5_163237.log
# Weighted Readout

## Plan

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

## Result

This is item 3 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163231.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| Weighted | 0 | 0.8322 | 0.7083 | 187/264 | 20831 | PASS |
| Weighted | 1 | 0.8462 | 0.6894 | 182/264 | 29284 | PASS |
| Weighted | 2 | 0.8252 | 0.7424 | 196/264 | 20405 | PASS |

**Reference means:** best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
Weighted means: best validation 0.8345 plus or minus 0.0107, test 71.34 percent
plus or minus 2.69. All gates pass.

**Verdict:** rejected. The weighted readout is 0.2 validation points below the
reference and 0.5 test points above, both far inside the noise band. A linear
time ramp on output counts does not help this model. The late-half variant was
level and the final-window variant regressed, so the readout-change family is
now exhausted at this recipe. This closes item 3 in to_test.md.

Raw logs: logs/weighted_0_163231.log through weighted_5_163231.log

# Final Window Readout

## Plan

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

## Result

This is item 1 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163218.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| Final readout | 0 | 0.7692 | 0.6023 | 159/264 | 20831 | PASS |
| Final readout | 1 | 0.6993 | 0.5947 | 157/264 | 25099 | PASS |
| Final readout | 2 | 0.7483 | 0.6591 | 174/264 | 20405 | PASS |

**Reference means:** best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
Final-readout means: best validation 0.7389 plus or minus 0.0359, test 61.87
percent plus or minus 3.52. All gates pass.

**Verdict:** rejected. The final-10-percent readout loses 9.8 validation points and
9.0 test points, far beyond the noise band. Strongly time-local readout does not
help this model; the late-half version was level and the final-window version is
a clear regression. This closes item 1 in to_test.md.

Raw logs: logs/final_0_163218.log through final_5_163218.log
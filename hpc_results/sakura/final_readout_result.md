# Final-window readout screen result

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

Reference means: best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
Final-readout means: best validation 0.7389 plus or minus 0.0359, test 61.87
percent plus or minus 3.52. All gates pass.

Verdict: rejected. The final-10-percent readout loses 9.8 validation points and
9.0 test points, far beyond the noise band. Strongly time-local readout does not
help this model; the late-half version was level and the final-window version is
a clear regression. This closes item 1 in to_test.md.

Raw logs: ~/dvs/train/runs/final_0_163218.log through final_5_163218.log

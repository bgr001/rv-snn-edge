# Step-shift 9 screen result

This is item 2 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163225.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference step 8 | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference step 8 | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference step 8 | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| Step 9 | 0 | 0.7063 | 0.6402 | 169/264 | 29568 | PASS |
| Step 9 | 1 | 0.6923 | 0.6742 | 178/264 | 29876 | PASS |
| Step 9 | 2 | 0.6783 | 0.6364 | 168/264 | 27749 | PASS |

Reference means: best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
Step-9 means: best validation 0.6923 plus or minus 0.0140, test 65.03 percent
plus or minus 2.08. All gates pass.

Verdict: rejected. Coarser 15.6 ms bins lose 14.5 validation points and 5.8 test
points against the same-batch reference, far beyond the noise band. Step 7 was
not promoted and step 9 is a clear regression. The 7.8 ms bin width in the
shipped model is the best of the three tested. This closes item 2 in to_test.md.

Raw logs: ~/dvs/train/runs/step9_0_163225.log through step9_5_163225.log

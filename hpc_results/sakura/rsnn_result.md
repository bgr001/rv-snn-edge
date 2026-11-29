# RSNN screen result

Six h96 20-epoch runs at 16-bit voltage semantics, window 2000 ms,
tick-anchored binning, pool 4, cap 7, beta 7/8, validation subjects 9/17/20,
full 264-recording test. Slurm array job 163196, reference seeds on cn19 to
cn21 and RSNN seeds on cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 19 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 17 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 12 | 0.7045 | 191/264 | 20445 | PASS |
| RSNN | 0 | 0.7762 | 15 | 0.6439 | 170/264 | 22565 | PASS |
| RSNN | 1 | 0.7902 | 17 | 0.6780 | 179/264 | 25787 | PASS |
| RSNN | 2 | 0.7762 | 18 | 0.6553 | 173/264 | 25052 | PASS |

Reference means: best validation 0.8368 plus or minus 0.0145, test 70.83
percent. RSNN means: best validation 0.7809 plus or minus 0.0081, test 65.91
percent plus or minus 1.74. All six seeds pass the hardware gate. Clock-driven
and event-driven integer predictions are identical on all samples; spike-count
agreement is 0.9962 in every run, matching the feedforward baseline.

Verdict: rejected. The recurrent model loses 5.6 validation points and 4.9 test
points against the same-batch reference, both beyond the pre-committed three-seed
noise band for validation. Adding recurrence did not improve the mirror-pair
problem enough to pay for itself at this training length. This closes the last
item in the training plan.

Raw logs: ~/dvs/train/runs/rsnn_0_163196.log through rsnn_5_163196.log

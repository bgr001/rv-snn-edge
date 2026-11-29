# Mirror-pair margin loss screen result

This is item 6 in to_test.md. Six h96 20-epoch runs at 16-bit voltage semantics,
window 2000 ms, tick-anchored binning, pool 4, cap 7, beta 7/8, validation
subjects 9/17/20, full 264-recording test. Slurm array job 163258.

| Arm | Seed | Best validation | Test | Test count | Peak | Gate |
|---|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8531 | 0.7311 | 193/264 | 20814 | PASS |
| Reference | 1 | 0.8322 | 0.6894 | 182/264 | 29284 | PASS |
| Reference | 2 | 0.8252 | 0.7045 | 191/264 | 20445 | PASS |
| Margin | 0 | 0.5315 | 0.4773 | 126/264 | 29656 | PASS |
| Margin | 1 | 0.5035 | 0.4545 | 120/264 | 22080 | PASS |
| Margin | 2 | 0.4755 | 0.4205 | 111/264 | 31346 | PASS |

Reference means: best validation 0.8368 plus or minus 0.0145, test 70.83 percent.
Margin means: best validation 0.5035 plus or minus 0.0280, test 45.08 percent
plus or minus 2.86. All gates pass.

Verdict: rejected. The mirror-pair margin term at weight 0.5 collapses accuracy
by 33.3 validation points and 25.8 test points. It overwhelms the rate loss and
destroys the learned output distribution rather than refining the mirror pairs.
This closes item 6 in to_test.md.

Raw logs: ~/dvs/train/runs/margin_0_163258.log through margin_5_163258.log

# Sakura reference arm

Recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test.
Slurm array job 163138, three tasks on cn19, cn20 and cn21.

| Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---:|---:|---:|---:|---:|---:|---|
| 0 | 0.8531 | 19 | 0.7311 | 193/264 | 20814 | PASS |
| 1 | 0.8322 | 17 | 0.6894 | 182/264 | 29284 | PASS |
| 2 | 0.8252 | 12 | 0.7045 | 186/264 | 20445 | PASS |

Means: best validation 0.8368 plus or minus 0.0145. Test 70.83 percent plus
or minus 2.11. All gates pass. Seed 1 has 1.1 times headroom; seeds 0 and 2
have 1.6 times.

This is the baseline for the same-batch symmetry augmentation screen. A gain
below about 4.5 validation points is not evidence under the three-seed noise
rule. The augmented arm therefore needs a mean above about 0.8818 with all
gates passing before promotion can be considered.

Raw logs: ~/dvs/train/runs/ref_0_163138.log, ref_1_163138.log, ref_2_163138.log

# Symmetry augmentation screen result

Recipe: identical to the Sakura reference arm, with training-only event time
reversal at probability 0.5 and horizontal flip at probability 0.5, applied
independently. Slurm array job 163147, three tasks on cn19, cn20 and cn21.

| Seed | Best validation | Epoch | Test | Test count | Peak | Gate |
|---:|---:|---:|---:|---:|---:|---|
| 0 | 0.6503 | 17 | 0.5152 | 136/264 | 29545 | PASS |
| 1 | 0.6154 | 12 | 0.4924 | 130/264 | 22369 | PASS |
| 2 | 0.6224 | 15 | 0.5455 | 144/264 | 28073 | PASS |

Means: best validation 0.6294 plus or minus 0.0185. Test 51.77 percent plus
or minus 2.66. All gates pass.

Verdict: rejected. The reference arm from the same batch reached 0.8368 plus
or minus 0.0145 best validation and 70.83 percent test. The augmented arm is
about 20.7 validation points and 19.1 test points lower, far beyond the
three-seed noise band. No 40-epoch confirmation is warranted.

Possible causes, to be treated as hypotheses rather than findings: the label
maps may be wrong for some classes, time reversal may be physically invalid
for gestures that are not reversible, or probability 0.5 for both transforms
may be too aggressive. Any future rerun needs a fresh pre-commit and sample
checks before training.

Raw logs: ~/dvs/train/runs/aug_0_163147.log, aug_1_163147.log, aug_2_163147.log

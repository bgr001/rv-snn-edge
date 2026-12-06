# Stage 1 augmentation

The arm adds a training-only spatial shift of up to two pooled pixels with wraparound and a temporal jitter of up to one frame with zero fill. It runs at the shipped recipe and 32-bit voltage: dense h96, 40 epochs, 2000 ms windows, pool 4, cap 7, beta 7/8, seed set 0 to 8, validation subjects 9/17/20, full 264-recording test. Slurm array 163542.

## Completion

Four seeds completed: 1, 2, 3 and 8. Seed 0 was killed by the node at 26 minutes with signal 9, after its best validation was already recorded. Seeds 4 to 7 reached epoch 33 or 34 before the 45-minute array limit expired, so they have a best validation but no test result. The time limit was too tight for the slower nodes.

## Completed seeds

| Seed | Best validation | Test | Peak |
|---:|---:|---:|---:|
| 1 | 0.7203 | 0.6932 | 39,436 |
| 2 | 0.7552 | 0.6591 | 30,148 |
| 3 | 0.7203 | 0.6970 | 33,609 |
| 8 | 0.7203 | 0.7197 | 33,901 |

The completed-seed mean best validation is 0.7290 with standard deviation 0.0174, and mean test is 69.23 percent with standard deviation 2.50. The same-batch reference is 0.8788 validation and 75.50 percent test. The arm loses 15.0 validation points and 6.3 test points.

The partial seeds do not change the verdict. Their best validation before the timeout was 0.6923, 0.7762, 0.7762 and 0.6923, so even the best partial run is more than ten points below the reference.

## Reading

The arm is rejected. Warping the spatial layout removes the position cue that separates left from right and clockwise from counterclockwise, which is the same failure mode as the earlier time reversal and flip augmentation. The regularizer is wrong for this dataset even though the model overfits.

Two operational notes follow. The augmentation raises peak voltage to between 30,148 and 39,436, and one seed exceeds the int16 limit, so it would clamp on the 16-bit deployment target. Future 40-epoch arrays should use a time limit of at least 75 minutes so slower nodes do not time out.

The next arm is the optimization package at a fixed 40-epoch budget against the same reference: AdamW, weight decay 1e-4, dropout 0.1 and cosine decay. It targets the overfitting without disturbing the spatial layout. Length is tested separately only if that package helps.

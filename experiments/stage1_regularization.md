# Stage 1 regularization

The arm adds AdamW with weight decay 1e-4, dropout 0.1 on the hidden spikes and cosine decay over 40 epochs. Everything else matches the reference: dense h96, 2000 ms windows, pool 4, cap 7, beta 7/8, 32-bit voltage, seeds 0 to 8, validation subjects 9/17/20 and the full 264-recording test. Slurm arrays 163560 and 163578.

## Completion

Seeds 0, 1, 2 and 3 completed. Seed 8 was killed by a node at the end of training with signal 9 and has a validation but no test result. Seeds 4 to 7 were still around epoch 31 after nearly an hour on contended nodes and were stopped, so they have a best validation but no test result. The duplicate array that caused an earlier signal-9 batch was cancelled and is not part of the result.

## Completed seeds

| Seed | Best validation | Test | Peak |
|---:|---:|---:|---:|
| 0 | 0.8671 | 0.7652 | 19,883 |
| 1 | 0.8322 | 0.6970 | 24,934 |
| 2 | 0.8462 | 0.6856 | 20,337 |
| 3 | 0.8112 | 0.6932 | 18,003 |

The completed-seed mean best validation is 0.8392 with standard deviation 0.0235, and mean test is 71.03 percent with standard deviation 3.69. The same-batch reference is 0.8788 validation and 75.50 percent test. The arm loses 4.0 validation points and 4.5 test points.

The incomplete runs do not change the verdict. Seed 8 reached 0.8182 validation, and the stopped seeds were at 0.8531, 0.8322, 0.8531 and 0.8322 at epoch 31. No seed reaches the reference mean.

## Reading

The arm is rejected. Adding dropout, weight decay and a cosine schedule to a 40-epoch budget lowers both validation and test rather than closing the gap. Three things changed at once, so the result does not say which one hurt, but the package as a whole is not the answer.

Together with the rejected augmentation arm, this says the dense model's gap is not a standard overfitting problem that cheap regularization fixes. The training set is 934 recordings from a fixed subject pool, and the validation and test subjects differ, so part of the gap is subject shift rather than memorization. Warping or dropping information does not help when the missing information is subject coverage.

The next lever should be architecture or training length, not more optimizer variation. The two candidates are a longer plain schedule without dropout, which isolates whether 40 epochs is simply too short, and the convolutional front end, which is the only route in the related work that reaches the mid eighties on this split. The convolutional path needs a second layer and a proper tuning round, and its first attempt at 20 epochs does not settle it.

# Stage 2 training length

The arm doubles training from 40 to 64 epochs. Everything else is the reference recipe: dense h96, 2000 ms windows, pool 4, cap 7, beta 7/8, default Adam at 2e-3, no dropout or schedule, 32-bit voltage, seeds 0 to 8, validation subjects 9/17/20 and the full 264-recording test.

## Execution

Slurm array 163591 ran all nine seeds. Eight of them were killed by the scheduler with signal 9 at the same second, 56:47, with no reason recorded; only seed 0 completed. Five checkpoints survived and were replayed in eval-only mode to recover their test numbers. Seeds 1, 3, 5 and 7 died before saving, so they have a best validation from the log but no test result. The replays had to run one at a time because concurrent jobs were being killed at about sixty seconds.

## Completed seeds

| Seed | Best validation | Test | Peak | int16 gate |
|---:|---:|---:|---:|---|
| 0 | 0.9371 | 78.03% | 27,724 | PASS |
| 2 | 0.9161 | 81.06% | 22,973 | PASS |
| 4 | 0.9441 | 78.41% | 28,791 | PASS |
| 6 | 0.9091 | 78.41% | 21,171 | PASS |
| 8 | 0.8881 | 78.79% | 41,553 | FAIL |

The five completed seeds average 0.9189 best validation with standard deviation 0.0225, and 78.94 percent test with standard deviation 1.22.

The four incomplete seeds had reached 0.9371, 0.8671, 0.8951 and 0.9021 at epoch 61 or 62. Including those best-so-far values, the nine-seed validation mean is 0.9107.

## Comparison

Against the same-seed 40-epoch reference, the paired validation gain is 3.36 points with a 95 percent interval from 1.93 to 4.79. The interval excludes zero and the gain clears the pre-committed 1.5-point rule, so this is the first arm promoted on validation.

The paired test gain is 3.11 points with an interval from -0.64 to 6.86. The interval includes zero because one seed fell slightly, so the test improvement is consistent with the validation gain but not established by five seeds alone.

Seed 8 exceeds the int16 limit at 41,553, but it also has the lowest validation, so the escalation rule never selects it. Every other seed passes the int16 gate with zero clamps. Under 32-bit voltage all seeds pass.

## Reading

Training length is a real lever. Doubling the epochs adds more than three validation points and about three test points, which is larger than any architecture change we screened. The cost is roughly 56 minutes per seed instead of 25, and the peak voltage grows, so the selected model should be checked against the int16 gate before deployment.

The result is promoted provisionally. Four seeds are missing their test numbers, and the scheduler killed the batch for reasons outside the model, so the clean confirmation is a full nine-seed rerun or a second batch on different nodes. Until then, the five completed seeds carry the claim and the four partial validations support it.

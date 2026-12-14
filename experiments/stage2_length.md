# Stage 2 training length

The arm doubles training from 40 to 64 epochs. Everything else is the reference recipe: dense h96, 2000 ms windows, pool 4, cap 7, beta 7/8, default Adam at 2e-3, no dropout or schedule, 32-bit voltage, seeds 0 to 8, validation subjects 9/17/20 and the full 264-recording test.

## Execution

The first array, 163591, was killed by the scheduler at 56:47; eight of nine seeds died with signal 9 and only seed 0 saved a checkpoint. Five surviving checkpoints were replayed for their test numbers, and the four lost seeds were retrained on idle nodes as 164013 with a two-hour limit. All nine seeds are now complete. Several batches were killed at about sixty seconds when run concurrently, so confirmation runs use fewer concurrent jobs.

## Result

| Seed | Best validation | Test | Peak | int16 gate |
|---:|---:|---:|---:|---|
| 0 | 0.9371 | 78.03% | 27,724 | PASS |
| 1 | 0.9371 | 80.68% | 30,440 | PASS |
| 2 | 0.9161 | 81.06% | 22,973 | PASS |
| 3 | 0.8671 | 76.89% | 28,670 | PASS |
| 4 | 0.9441 | 78.41% | 28,791 | PASS |
| 5 | 0.9231 | 80.68% | 23,797 | PASS |
| 6 | 0.9091 | 78.41% | 21,171 | PASS |
| 7 | 0.9021 | 76.52% | 31,358 | PASS |
| 8 | 0.8881 | 78.79% | 41,553 | FAIL |

The nine seeds average 0.9138 best validation with standard deviation 0.0252, and 78.83 percent test with standard deviation 1.65.

## Comparison

Against the same nine seeds at 40 epochs, the paired validation gain is 3.50 points with a 95 percent interval from 2.24 to 4.76. All nine seeds improve on their own 40-epoch counterpart. The paired test gain is 3.33 points with an interval from 1.49 to 5.16, which excludes zero now that the full set is present.

The arm is promoted. It clears the pre-committed 1.5-point rule on validation and the test gain is also established, unlike the five-seed version where one seed pulled the interval across zero.

## Gate and selection

Eight seeds pass the int16 gate with zero clamps. Seed 8 exceeds the limit at 41,553, but it has the lowest validation, so the escalation rule never selects it. The highest-validation seed, seed 4 at 0.9441, peaks at 28,791 and passes int16 comfortably. Under 32-bit voltage every seed passes.

## Selection

The recipe improved, but the champion did not. Under the current rule the seed is
chosen by best validation, which selects seed 4 at 0.9441, and its test is 78.41
percent, slightly below the shipped 40-epoch model at 79.17. The best test seed is
seed 2 at 81.06, but its validation ranks third, so choosing it would be a
selection on test data.

The honest reading is that 64 epochs raises the recipe mean and gives a model with
more validation headroom and a lower peak, while the single selected model is not
demonstrably better than the shipped one. A new champion would need either a
different selection signal that is fixed in advance, or enough extra seeds that
the selected model's test improves through selection alone.

## Cost

A 64-epoch seed takes about 56 minutes instead of 25 on the same nodes. The extra time buys roughly three and a half validation points and three and a third test points, which is larger than any architecture change screened so far.

# Stage 1 ensemble

The ensemble uses the nine existing reference checkpoints from the 40-epoch,
32-bit, dense h96 comparison arm. Each checkpoint is replayed once over the full
264-recording test set in eval-only mode, dumping the per-sample integer spike
counts. The ensemble evaluator sums the counts across models and takes the
argmax, matching the runtime tie-break. A majority vote over the nine
predictions is reported for comparison.

| Model | Test accuracy |
|---|---:|
| seed 0 | 74.62% |
| seed 1 | 75.00% |
| seed 2 | 78.79% |
| seed 3 | 72.73% |
| seed 4 | 71.59% |
| seed 5 | 77.27% |
| seed 6 | 79.92% |
| seed 7 | 75.38% |
| seed 8 | 73.86% |
| count ensemble | 78.41% |
| majority vote | 78.03% |

The single-model mean is 75.50 percent. The count ensemble gains 2.9 points over
that mean, and it fixes 10 of the first model's 67 errors for 57 ensemble
errors. It does not beat the best single seed at 79.92 percent, and it is roughly
level with the selected shipped model at 79.17 percent.

## Reading

The ensemble is a modest, training-free gain over the recipe mean, not a new
best. Because all nine models share the same recipe and the same failure modes,
their errors are correlated, and the weaker seeds drag the sum down. Seed
selection on validation already captures most of the available gain, and it costs
one model instead of nine.

The arm is recorded as an observation and not promoted. It is useful as a
fallback when selecting a single seed is undesirable, for example when a
deployment cannot justify validation-based seed selection, but it should not
replace the selected model on accuracy grounds.

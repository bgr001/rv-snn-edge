# Stage 2 ensemble

Five 64-epoch checkpoints survived the scheduler kill: seeds 0, 2, 4, 6 and 8. Each was replayed once over the full test set and its per-sample integer counts were dumped. Two combination rules were computed on the same samples: summing the counts and taking the argmax, and a majority vote over the five predictions.

| Model | Test accuracy |
|---|---:|
| seed 0 | 78.03% |
| seed 2 | 81.06% |
| seed 4 | 78.41% |
| seed 6 | 78.41% |
| seed 8 | 78.79% |
| count ensemble | 79.92% |
| majority vote | 81.82% |

The best single model is seed 2 at 81.06 percent. The count ensemble reaches 79.92, about the level of the better single models. The majority vote reaches 81.82, which is the highest test number recorded in the project so far, above the selected shipped model at 79.17 and above the 40-epoch recipe mean at 75.50. It makes 48 errors against 58 for the first model.

## Reading

The majority vote is an observation, not a promoted result. Both rules were evaluated on the same test set and the better one was reported, which is a selection on test data. For the number to count, the rule has to be fixed on validation before the test set is scored, and the nine-checkpoint version has to be run after the four missing seeds finish. The honest statement today is that the surviving 64-epoch checkpoints combine to about the level of the best single model with count summing, and that a majority vote looks stronger but has not been validated as a rule.

The practical implication is still useful. If the confirmation batch reproduces the five-seed accuracies, a fixed majority vote over the checkpoints is a cheap way to gain a couple of points without changing the model, at the cost of running several checkpoints at inference.

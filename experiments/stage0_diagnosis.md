# Stage 0 diagnosis

The diagnostic run uses the shipped recipe with the current script: dense h96, 40 epochs, 2000 ms windows, pool 4, cap 7, beta 7/8, 16-bit voltage, seed 2, validation subjects 9/17/20 and the full 264-recording test. Slurm job 163541. Its test accuracy is 79.17%, which reproduces the shipped seed exactly and confirms the diagnostic mode does not change the model.

## Learning curves

Training accuracy passes 0.95 by epoch 20 and reaches 0.9766 at epoch 39. Validation peaks at 0.8951 at epoch 33, where training is 0.9785, and ends at 0.8741. The gap is 8.3 points at the best epoch and about 10 points at the end. The model is overfitting the training subjects rather than underfitting.

| Epoch | Train accuracy | Validation accuracy |
|---:|---:|---:|
| 20 | 0.9453 | 0.8042 |
| 26 | 0.9551 | 0.8671 |
| 33 | 0.9785 | 0.8951 |
| 39 | 0.9766 | 0.8741 |

## Hidden layer health

The hidden layer is not dead but it is wasteful. Over a full pass of the training set, 21 of 96 hidden neurons never fire, which is 21.9 percent of the layer. On a fixed batch the mean rate is 0.369 spikes per neuron per timestep, the median is 0.345 and some neurons fire on every timestep. Weight gradients are small but not collapsing: the hidden weight norm averages about 9e-3 per step and the output weight norm about 4.5e-2.

The int8 grid is not saturating. Hidden weights use 7 fractional bits with maximum magnitude 82 of 127, and output weights use 6 fractional bits with maximum 93 of 127, so no weight sits at the int8 limit. The gate is comfortable at peak 24,232 with zero clamps.

## Error structure

The confusion matrix repeats the pattern from the shipped model. Backward roll has the weakest recall at 8 of 13, with two of its errors going to left-hand roll and one each to hand clap, right-hand wave, right-arm counterclockwise and left-hand roll. Right-arm clockwise rotation recalls 10 of 13, with three errors going to right-arm counterclockwise. The mirror pairs remain the dominant confusion, and class 10 accounts for most of the remaining loss.

## Reading

The binding problem is generalization, not capacity. Training accuracy is close to saturation while validation sits 8 to 10 points lower, and a fifth of the hidden layer never fires. Adding width or depth would mostly add parameters to memorize the training subjects faster. The first Stage 1 arm should therefore be the regularization and augmentation package, followed by the longer schedule, and the test-time ensemble can be measured without retraining. Width 112 stays a later check, taken only if the regularized model shows that training accuracy itself has become the limit.

One caveat: this is a single seed. The exact test reproduction is reassuring, but the gap should be confirmed across seeds before it is treated as a precise number.

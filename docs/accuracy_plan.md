# Accuracy plan

The shipped dense h96 model reaches 79.17 percent on the selected seed, with a
three-seed recipe mean of 76.52 percent test and 0.8065 best validation. The
current-script nine-seed 40-epoch reference reaches 0.8788 validation and 75.50
percent test. Every neural or architectural tweak screened so far failed at this
budget: adaptive thresholds, recurrence, adaptive recurrence, liquid time
constants, stacked depth, a single convolutional layer and every readout
variant. The only measured wins were hidden width 80 to 96 and training length
20 to 40 epochs. This plan targets that gap.

## Evaluation protocol

All comparisons use the same fixed subject-disjoint split. Validation is the
three held-out training subjects 9, 17 and 20, which is 143 recordings at 13 per
class. The test set is the standard 264 recordings at 24 per class and is scored
once, after selection.

An arm runs with nine seeds, a same-batch reference and 40 epochs unless the arm
is explicitly about training length. Promotion requires a paired gain whose 95
percent interval excludes zero, a gain of at least 1.5 validation points, and a
hardware gate pass with zero clamps. Test results are reported but never used
for selection. A gain below the interval is recorded as an observation, not a
promotion.

## Stage 0, diagnosis

One 40-epoch run records training and validation accuracy per epoch, gradient
norms, the number of hidden neurons that never fire, the spike rate per layer,
the weight and voltage distributions and the confusion matrix.

The decision is whether the model underfits or overfits. Training accuracy far
above validation points to regularization and data. Both low points to capacity
and training length. Every later stage depends on this answer.

## Stage 1, cheap training-only arms

These arms need no hardware change and use nine seeds each.

The optimization package combines AdamW, dropout at 0.1 and cosine decay over 80
epochs. It is one arm rather than four, because single-knob changes against a
tuned baseline hide interactions.

The augmentation package applies a spatial shift of one to two pixels with
wraparound and a temporal jitter of one frame. It does not use time reversal,
which destroyed the model in the earlier symmetry screen.

The readout arm classifies from the output membrane at the final step instead of
the accumulated spike count.

The test-time arm uses multi-crop averaging and a seed ensemble. It is evaluated
by replaying existing checkpoints, so it costs no training.

## Stage 2, capacity and quantisation

These arms run only if Stage 0 shows underfitting.

Width 112 fits in arithmetic at about 230.7 kB of weights, leaving roughly 31 kB
of the scratchpad, and has never been run.

Fractional cap 8 doubles the voltage scale, so the integer threshold becomes 256
and peaks roughly double. It is safe under 32-bit voltage and likely fails the
int16 gate, so it is screened under 32-bit first.

Training for 120 epochs with cosine decay and dropout tests whether the 40-epoch
budget is the limit.

## Stage 3, convolutional front end

Two convolutional layers with max pooling, 80 to 120 epochs and the
augmentation package, evaluated with the same protocol. This is the only route
in the related work that plausibly reaches the mid eighties on this split. It
needs a new convolutional hardware block, and the earlier single average-pooled
layer at 20 epochs does not settle the question.

## Stage 4, confirmation

An arm that clears Stage 1 or Stage 2 is confirmed on an independent seed set or
a second split, then gated, then scored on the test set once. Only a confirmed
arm replaces the shipped model.

## What not to do

Three-seed 20-epoch screens cannot resolve gains below about 4.5 validation
points and are not a basis for promotion.

Single-knob changes against a tuned baseline hide interactions and should be
packaged.

Time reversal augmentation is known to destroy this model.

Depth without normalization, initialization and a longer budget failed three
times at 40 epochs and should not be repeated unchanged.

The test set is never used for selection or tuning.

## Compute cost

A 40-epoch h96 run takes about 25 minutes on one node, with occasional runs near
60 minutes under contention. Eighty epochs takes about 50 to 60 minutes and 120
epochs about 75 to 90 minutes. Nine seeds in parallel take roughly 1 to 1.5
hours of wall time at 80 epochs. Runs longer than 120 epochs should use the mid
queue rather than the two-hour short queue.

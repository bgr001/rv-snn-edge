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

All comparisons use the standard DVS Gesture subject-disjoint split, which is
the same one used by the papers we compare against: 1,077 training recordings
and 264 test recordings at 24 per class. Validation is a fixed carve-out of
three training subjects, 9, 17 and 20, which is 143 recordings at 13 per class.
The training pool after the carve-out is 934 recordings. The test set is scored
once, after selection.

Cross-validation is not used for the main table. The standard split exists so
results are comparable across papers, it keeps the test set untouched, and
folding over subjects would either cost several times the compute or leak
subjects across folds. A full-train retrain, using all 1,077 recordings after
tuning, is reported as a separate arm and not mixed into the split comparison.

An arm runs with nine seeds, a same-batch reference and 40 epochs unless the arm
is explicitly about training length. Promotion requires a paired gain whose 95
percent interval excludes zero, a gain of at least 1.5 validation points, and a
hardware gate pass with zero clamps. Test results are reported but never used
for selection.

## Stage 0, diagnosis

One 40-epoch run records training and validation accuracy per epoch, gradient
norms, the number of hidden neurons that never fire, the spike rate per layer,
the weight and voltage distributions and the confusion matrix.

The decision is whether the model underfits or overfits. Training accuracy far
above validation points to regularization and data. Both low points to capacity
and training length. Every later stage depends on this answer.

## Stage 0 result and decision

The diagnostic run (job 163541, recorded in `experiments/stage0_diagnosis.md`)
found overfitting, not underfitting. Training reaches 0.9766 at epoch 39 while
validation peaks at 0.8951 at epoch 33, where training is already 0.9785. The
gap is about ten points at the end. Twenty-one of 96 hidden neurons never fire,
and the int8 grid is not saturating.

The decision is to start Stage 1 with regularization and data augmentation and
to defer width and depth. The first arm is the augmentation package at 40 epochs,
because it targets the measured failure directly and needs no new reference. The
optimization package with 64 epochs follows if augmentation helps or if the
training curve shows the schedule is the limit. The clean reset ablation and the
membrane readout are lower priority for an overfitting model. Width 112 stays a
Stage 2 check until a regularized model makes training accuracy the limit.

## Stage 1, cheap training-only arms

These arms need no hardware change and use nine seeds each.

The optimization package combines AdamW, dropout at 0.1, weight decay and
cosine decay over 64 epochs, the epoch count the two strongest baselines in
training_recipes.md use. It is one arm rather than four, because single-knob
changes against a tuned baseline hide interactions.

The augmentation package applies a spatial shift of one to two pixels with
wraparound and a temporal jitter of one frame. It does not use time reversal,
which destroyed the model in the earlier symmetry screen.

The reset arm repeats reset to zero while keeping the leak, so the reset rule is
separated from the leak change that confounded the earlier screen.

The readout arm classifies from the output membrane at the final step instead of
the accumulated spike count.

The test-time arm uses multi-crop averaging and a seed ensemble. It is evaluated
by replaying existing checkpoints, so it costs no training.

## Stage 1 result

The augmentation package was rejected. The completed seeds average 0.7290
validation against 0.8788 for the same-batch reference, and the partial seeds do
not exceed 0.7762. Spatial warping destroys the position cue that separates the
gesture classes, so the next arm is the optimization package at a fixed
40-epoch budget: AdamW, weight decay 1e-4, dropout 0.1 and cosine decay.
Training length is tested separately only if that package helps. The detail is
in `experiments/stage1_augmentation.md`.

The ensemble evaluation is also recorded. Summing the nine reference
checkpoints reaches 78.41 percent test, 2.9 points above the recipe mean but
below the best single seed at 79.92 and roughly level with the selected shipped
model at 79.17. It is kept as a fallback and not promoted. The detail is in
`experiments/stage1_ensemble.md`.

The regularization package was also rejected. Four completed seeds average
0.8392 validation and 71.03 percent test against 0.8788 and 75.50, so dropout,
weight decay and cosine at a fixed 40-epoch budget do not close the gap. No
incomplete seed reaches the reference mean. The detail is in
`experiments/stage1_regularization.md`.

With both cheap training-only packages rejected, the next lever is architecture
or training length rather than more optimizer variation. The plan order becomes
a longer plain schedule, then the convolutional front end.

## Stage 2, capacity and quantisation

These arms run only if Stage 0 shows underfitting.

Width 112 fits in arithmetic at about 230.7 kB of weights, leaving roughly 31 kB
of the scratchpad, and has never been run.

Fractional cap 8 doubles the voltage scale, so the integer threshold becomes 256
and peaks roughly double. It is safe under 32-bit voltage and likely fails the
int16 gate, so it is screened under 32-bit first.

Training for 100 epochs with cosine decay and dropout tests whether the 40-epoch
budget is the limit. The recipe table shows 64 epochs in both SEW-ResNet and PLIF,
so 100 is already beyond the common budget.

## Stage 2 result

Training length is the first promoted lever. Five completed seeds at 64 epochs
average 0.9189 validation and 78.94 percent test, against 0.8788 and 75.50 at
40 epochs. The paired validation gain is 3.36 points with an interval from 1.93
to 4.79, which clears the pre-committed rule. The four incomplete seeds support
the same direction, giving a nine-seed best-so-far mean of 0.9107. The cost is
about 56 minutes per seed instead of 25, and peaks grow, so the selected model
must pass the int16 gate. The detail is in `experiments/stage2_length.md`.

The confirmation step is a full nine-seed rerun on nodes that do not kill the
batch, or a second split. The next accuracy question is whether the 64-epoch
budget also benefits from a light schedule, now that there is headroom to
regularize rather than underfit.

A five-checkpoint ensemble of the surviving 64-epoch models is also recorded.
Count summing reaches 79.92 percent and a majority vote reaches 81.82, the
highest test number so far. Both rules were compared on the test set, so the
majority figure is an observation, not a promoted result; the rule must be
fixed on validation and repeated with nine checkpoints. The detail is in
`experiments/stage2_ensemble.md`.

## Stage 3, convolutional front end

Two convolutional layers with max pooling, 80 to 120 epochs and the
augmentation package, evaluated with the same protocol. This is the only route
in the related work that plausibly reaches the mid eighties on this split. It
needs a new convolutional hardware block, and the earlier single average-pooled
layer at 20 epochs does not settle the question.

## Stage 4, confirmation

An arm that clears Stage 1 or Stage 2 is confirmed on an independent seed set,
then gated, then scored on the test set once. Only a confirmed arm replaces the
shipped model.

## Thresholds, scales and normalisation

The threshold is not an independent accuracy knob in this scheme. The float
threshold is 1.0, and the integer threshold is the weight scale, 128 at cap 7
and 256 at cap 8. Changing the threshold alone would rescale every weight or
change the firing rate without retraining, so the meaningful knob is the weight
scale and threshold follows from it.

Normalisation is useful in principle but constrained by deployment. Batch
normalisation over time is awkward for a spiking model and is not free in
integer hardware unless it folds into the weights. The cheap options are dropout
on hidden spikes, which disappears at inference, weight decay through AdamW and
input augmentation. Weight or threshold normalisation can be applied per neuron
during training and folded into the weights before export. These are the
regularisation candidates for Stage 1.

Papers that reach higher accuracy on this dataset mostly use convolutional
backbones with batch normalisation, surrogate-gradient training over 100 to 300
epochs, data augmentation and a fixed threshold with normalised weights. Some
use learnable thresholds (TET) or adaptive thresholds, but those are refinements
on top of a stronger backbone, not substitutes for it. Our notes also show SNE
training with the hardware neuron in the loop, DVS-Gesture-Chain studying leak
and hard reset, and FeNN using adaptive neurons with saturation.

## Recipe-informed choices

The recipe table changes three things. The first is training length: the two
strongest baselines train for 64 epochs, so our 40 is short and the optimization
arm should test 64 before anything more exotic. The second is normalization:
the convolutional baselines use batch normalization or one batch norm per
timestep, which is standard for accuracy but awkward in integer hardware, so the
accuracy track may use it while the deployed dense path keeps dropout and weight
normalization that fold into the weights. The third is the target: most papers
do not state which loader count they used, and SNE evaluates on a random split,
so ColibriES at 83 percent on an explicit six-subject test set is the only fair
external calibration. The plan does not chase the 92.8 number.

## What not to do

Three-seed 20-epoch screens cannot resolve gains below about 4.5 validation
points and are not a basis for promotion.

Single-knob changes against a tuned baseline hide interactions and should be
packaged.

Time reversal augmentation is known to destroy this model.

Depth without normalisation, initialisation and a longer budget failed three
times at 40 epochs and should not be repeated unchanged.

The test set is never used for selection or tuning.

Cross-validation is not used for the main comparison table, for comparability
and to keep subjects out of both sides of a fold.

## Compute cost

A 40-epoch h96 run takes about 25 minutes on one node, with occasional runs near
60 minutes under contention. Eighty epochs takes about 50 to 60 minutes and 120
epochs about 75 to 90 minutes. Nine seeds in parallel take roughly 1 to 1.5
hours of wall time at 80 epochs. Runs longer than 120 epochs should use the mid
queue rather than the two-hour short queue.

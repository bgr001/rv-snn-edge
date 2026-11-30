# Mechanism instrumentation

The screening arms tested configurations. A configuration can fail while its
mechanism never moves, so the score alone cannot tell whether the idea or the
implementation was rejected. This record reports the internal quantity behind
each of four ideas. The training script and the saved checkpoints were read only.

## Recurrent matrix

The trained RSNN checkpoint holds a 96 by 96 int8 recurrent matrix. Its mean
absolute weight is 9.09, its largest absolute weight is 55, and 97.0 percent of
its entries are nonzero. No entry reaches the int8 limit of 127. Recurrence
therefore grew into a dense pathway of usable magnitude. The plain recurrent LIF
screen still lost 5.6 validation points against its same-batch reference. The
null is about the effect of recurrence in this recipe, not about a matrix that
failed to learn.

## Adaptive threshold

The ALIF checkpoint was replayed over 2048 forward calls on a 16 sample batch.
The adaptation variable has mean 16.2, standard deviation 20.4 and maximum 61.5,
with 59.4 percent of its entries positive. Per neuron time averages span 0 to
47.7 with standard deviation 12.7, and the mean within neuron time standard
deviation is 13.4. The fixed threshold is 1.0 and each adaptation unit adds
3/128 to it, so the most adapted neurons raise their threshold to about 2.5.
Adaptation builds a large and uneven threshold landscape across neurons and
through time. The adaptive LIF screens still failed to promote.

## Liquid time constants

The LTC checkpoint carries 96 distinct decay rates. They span 0.78 to 0.95 with
mean 0.865 and standard deviation 0.0496. On the replayed batch the per neuron
hidden spike averages span 0 to 16.0 with standard deviation 4.61. The assigned
decay spread produces a wide spread of neuron activity. Under 32 bit voltage
semantics the arm still tied its same-batch reference at 0.8369 against 0.8368
best validation.

## Symmetry augmentation

Both transforms were applied to 11 synthetic samples with probability one. All
11 samples changed polarity channel and mirrored the horizontal coordinate, and
all 11 labels matched the composed relabeling map. Ten of the 11 labels changed,
which is expected because one class is unmapped under both transforms. The
intended invariance is presented to training as specified.

## Reading

All four mechanisms are implemented and active. The failed screens are not
explained by inert mechanisms, a broken flip map or a recurrent matrix that
stayed at initialization. The enabling arm changes the conditions under which
the temporal mechanisms operate, rather than revisiting the same implementations.

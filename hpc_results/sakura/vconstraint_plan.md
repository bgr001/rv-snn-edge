# Voltage-aware constraint screen

This screen tests a training-time bound on the integrated excitation of hidden
neurons. The bound caps the positive weight sum of each hidden neuron at 12000.
On the shipped h80 model that sum has a maximum of 15509, a 95th percentile of
13083 and a mean of 8766, so 12000 trims only the most strongly driven neurons.

The target configuration is beta-mix 0.5 at 16-bit voltage, which previously
failed the gate on two of three seeds because the slower membrane pushes peak
voltage just over 32767. The question is whether the constraint removes the
gate failure without an accuracy cost.

| Arm | Seeds | Training rule |
|---|---|---|
| Reference | 0, 1, 2 | --beta-mix 0.5, no constraint |
| Constrained | 0, 1, 2 | --beta-mix 0.5 plus --v-constraint 12000 |

Common recipe: dense h80, window 2000 ms, tick-anchored binning, pool 4, cap 7,
20 epochs, validation subjects 9/17/20, full 264-recording test, 16-bit voltage
semantics. The default path still reproduces the Sakura fingerprint 0.3636 with
max_v 8487.

Decision rule: success requires all constrained seeds to pass the hardware gate
with zero clamps while the reference arm shows gate failures, and a constrained
mean best validation within 4.5 points of the reference mean, the three-seed
noise band. Promotion consideration additionally requires mean best validation
above 0.7452. The test set is scored once at the end of each run and is never
used for selection.

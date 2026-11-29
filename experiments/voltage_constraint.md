# Voltage Constraint

## Plan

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
semantics. The default path still reproduces the the cluster fingerprint 0.3636 with
max_v 8487.

Decision rule: success requires all constrained seeds to pass the hardware gate
with zero clamps while the reference arm shows gate failures, and a constrained
mean best validation within 4.5 points of the reference mean, the three-seed
noise band. Promotion consideration additionally requires mean best validation
above 0.7452. The test set is scored once at the end of each run and is never
used for selection.

## Result

Six h80 20-epoch runs with beta-mix 0.5 at 16-bit voltage semantics, window
2000 ms, tick-anchored binning, pool 4, cap 7, validation subjects 9/17/20,
full 264-recording test. Slurm array job 163183, reference seeds on cn19 to
cn21 and constrained seeds on cn22 to cn24.

| Arm | Seed | Best validation | Epoch | Test | Test count | Peak | Clamps | Gate |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| Reference | 0 | 0.8112 | 16 | 0.7121 | 188/264 | 33318 | 556 | FAIL |
| Reference | 1 | 0.7832 | 17 | 0.7008 | 185/264 | 33803 | 922 | FAIL |
| Reference | 2 | 0.8322 | 15 | 0.6667 | 176/264 | 33507 | 106 | FAIL |
| Constrained | 0 | 0.5874 | 13 | 0.5227 | 138/264 | 14643 | 0 | PASS |
| Constrained | 1 | 0.6014 | 6 | 0.5152 | 136/264 | 7571 | 0 | PASS |
| Constrained | 2 | 0.6294 | 19 | 0.5644 | 149/264 | 11779 | 0 | PASS |

**Reference means:** best validation 0.8089 plus or minus 0.0246, test 69.32
percent. Constrained means: best validation 0.6061 plus or minus 0.0214, test
53.41 percent plus or minus 2.65.

**Verdict:** rejected. The hard positive-sum projection at 12000 removes all gate
failures and lowers peak voltage to 7571 through 14643, but it costs 20.3
validation points and 15.9 test points. The pre-committed success criterion
required the constrained mean to stay within 4.5 validation points of the
reference; this is far outside that band. A blunt per-neuron weight projection
is therefore not a usable voltage-aware constraint. Any future attempt needs a
softer objective or a different quantity than the positive weight sum.

Raw logs: logs/vcon_0_163183.log through vcon_5_163183.log
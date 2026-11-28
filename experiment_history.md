# Experiment history and lessons

This is a narrative record of what has been tried, what worked and what failed
during the project. It includes the older N-MNIST work and the local DVS work.
It is not a raw result dump. No local DVS logs, checkpoints or headers are in
this repository, and the Sakura results will be added separately once the HPC
runs are complete. The two setups must not be mixed.

## Scope and style

Every number below was measured in the local setup unless the text says
otherwise. The purpose here is to preserve the reasoning, not to provide a
replacement for the full record. For the detailed tables and the exact ledger,
see the internal `detailed.md` outside this repository.

## N-MNIST: the first hardware-aware SNN

The first project was an event-driven SNN on the same CV32E40P core, using
N-MNIST with 2,312 inputs, one hidden LIF layer and int8 weights. The membrane
was a 16-bit integer with beta 7/8 implemented through a Q15 table and the
`cv.mulsRN` instruction, and neurons used threshold subtraction on firing.

The main result was hidden width 64 at 93.85 percent integer event-driven
accuracy with 144 kB of layer-1 weights. Hidden width 128 reached 94.95 percent
but needed 289 kB, more than the entire 256 kB scratchpad, so it was unusable on
this SoC regardless of accuracy. That established the central constraint of the
whole research line: accuracy is not the binding limit, memory is.

Step shifts 7, 8 and 9, corresponding to 3.9 ms, 7.8 ms and 15.6 ms bins,
differed by only about 0.3 points, with the shorter bin slightly better.
Merging the two polarity channels cost 2.6 points and doubled the peak absolute
membrane voltage, so polarity was kept as two input channels.

Quantisation aware training kept integer accuracy within 0.1 points of float
across the tested cases. This became the methodological anchor for all later
work: train with the arithmetic that will actually run on the chip.

A custom LIF instruction was added in the CV32E40P decode stage. That work later
became the basis for the collaborator's custom accumulate instruction and the
HWPE engine.

## DVS Gesture: from the first pipeline to the shipped model

The first single DVS run reached 65.9 percent under the original 1 s,
first-event-anchored pipeline. The main improvements came from three changes
with clear evidence.

First, the validation and test protocol was fixed. Validation selects the epoch
and the seed among gate-passing runs, and the test set is touched once at the
end. The escalation rule skips a failing top-validation seed and ships the next
best passing seed. Without this rule, several results would have been selected
from clamped models.

Second, 40 epochs was adopted after a controlled comparison. At 20 epochs the
best h80 recipe sat around 0.7552 mean best validation; at 40 epochs the same
family reached 0.7972, with identical values across seeds at the selected
point. This was the single biggest reliable accuracy mover.

Third, hidden width 96 was adopted. The h96 40-epoch promotion round reached
0.8065 mean best validation and 79.17 percent integer event test accuracy,
209 of 264 recordings, with peak magnitude 20,285, zero clamps and about 1.6
times voltage headroom. Its 197,760 bytes of weights use 75.4 percent of the
scratchpad. Hidden width 96 is the widest tested configuration that fits
comfortably. Hidden width 112 would also fit in arithmetic but was never run.
Hidden width 128 fills the scratchpad and was rejected before training.

The window was kept at 2 s for coverage rather than accuracy. Test accuracy was
flat across 1 s, 2 s and 3 s within roughly 67 to 71 percent in the screening
runs, while validation saturated by about 2 s.

The binning fix changed the measurement, not the accuracy. Tick-anchored
binning produced 127 frames where the legacy method produced 128, and the six-
seed comparison was statistically indistinguishable: 68.43 plus or minus 4.40
versus 67.17 plus or minus 5.52, with a paired delta of minus 1.26 points and a
95 percent interval from minus 9.04 to plus 6.51. The fix stands on correctness
only.

## What worked

Quantisation aware training was the most consistent win. On N-MNIST it held
integer accuracy within 0.1 points of float, and on DVS it made the golden
integer model a trustworthy predictor of the chip arithmetic.

Forty epochs and hidden width 96 were the two confident accuracy movers on DVS.
The shipped model came from those two changes plus the gate-compliant seed
selection rule.

The hardware gate was useful even though it was painful. It caught runs whose
weights pushed peak voltage past 32,767 and whose integer model clamped during
evaluation. At 20 epochs with 2 s, seed 2 failed the gate at 33,332 with 66
clamps, so seed 1 at 0.7552 validation shipped while seed 2 sat at 0.7832. The
escalation rule cost points but kept the model honest.

Per-class error analysis was another useful investment. The shipped model's
dominant errors were mirror pairs: 8 of 9 forward-roll errors were predictions
of backward roll, and 6 of 7 right-arm counterclockwise errors were predictions
of clockwise. There was also a left and right asymmetry: right-hand wave scored
16 of 24 versus 22 of 24 for left-hand wave, and right-arm counterclockwise
scored 17 of 24 versus 19 of 24 for left-arm counterclockwise.

## What failed

Slower membranes failed on both hardware and accuracy grounds. Beta 15/16 at
cap 7 overflowed on all three seeds, with peaks from 34,038 to 34,309. At cap 6
the runs passed the gate but lost 2.6 points against the cap-7 round and 7.5
points against the 40-epoch baseline.

Mixed-timescale membranes were a cheaper attempt at the same idea. Half the
hidden neurons used beta 15/16 and half kept beta 7/8. The mean validation of
0.7459 cleared the 0.7452 promotion bar by only 0.07 points, about one sixtieth
of the noise band, and two of three seeds failed the gate with 258 and 746
clamps at peaks of 33,599 and 34,036. The one passing seed was the weakest at
0.7203 validation and 64.4 percent test. This was not evidence of an accuracy
gain.

A stacked second LIF layer also failed. With hidden 96 followed by hidden 96,
mean best validation was 0.6900 against 0.7483 for the single-layer reference,
a 5.8 point regression beyond the noise band. All gates passed trivially, so
this was a pure accuracy failure. Test accuracy was 62.12 percent, about nine
points below the single-layer screening mean.

Convolution failed on both fronts. Conv-32 at cap 7 peaked at 63,367 to 77,276,
up to 2.4 times the int16 limit, and its screening mean validation was 0.6783
against 0.7483 for dense h80. Conv-128 peaked at 550,884 to 625,294 and needed
369 kB of state at int16 even before considering voltage, so it was dead on
memory as well.

Several training tricks were screened and dropped. Dropout 0.15 scored below
the 0.7552 baseline, hard LR decay killed real late-epoch gains, random
training windows hurt by 6 to 10 points, and the wider p8 input variant was
rejected. These negatives are as important as the positives because they stop
the project from chasing noise.

## What we learned

Seed noise is large. Three-seed validation differences below roughly 4.5 points
are not evidence, and test-mean differences below roughly 8 points are not
evidence either. A single run can look like a breakthrough for entirely
random reasons.

The hardware gate is a per-run property of the learned weight pattern, not a
property of the width or the seed label alone. The same seed at a different
width is a different lottery ticket. The escalation rule handles the rare
failure cheaply, but a training-time voltage constraint could turn the lottery
into a design property if it is ever worth the cost.

The 20-bit HWPE state changed the interpretation of the voltage failures. The
engine stores membrane potential in signed 20 bit registers with four guard
bits, but clamps back to signed 16 bit before checking the threshold. The extra
bits protect intermediate accumulation; they do not raise the effective
membrane limit. A real voltage improvement needs an RTL change and a matching
golden model change.

Cross-machine numerical drift is small but real. The Sakura reproduction of the
40-epoch h96 seed-2 champion differed from the local result by one test
recording and about 0.4 validation points, even though cache files and seeded
random streams matched. This is why the next experiments will use a reference
arm on Sakura rather than comparing directly against local numbers.

## Future improvements

The first experiment is label-aware symmetry augmentation. Time reversal must
invert event polarity because an event encodes the sign of a brightness
derivative, and the label map must swap forward and backward roll and the cw
and ccw pairs. Horizontal flip must relabel left and right and also flip
rotation direction. The experiment is training only and uses the same protocol
as the reference arm.

The mixed-beta experiment should be rerun with a golden model that uses wider
voltage semantics. Its accuracy question was never read cleanly because the
int16 gate vetoed two seeds. A wider voltage model is also the prerequisite for
any conv-32 revival.

Reset mode and bin width are two cheap temporal experiments. The current script
uses reset by subtraction and 7.8 ms bins. A hard-reset ablation and a step
shift 7 cache are both small changes with clear pre-committed comparisons.

Further out, a voltage-aware training constraint and a plain recurrent LIF
layer are the two architecture-level ideas. Recurrence is the only memory
mechanism tested nowhere in the project, but it is much more expensive to train
and must be judged with the same noise rules.

On the hardware side, the DVS vector exporter, the 32 by 32 event-index fix and
the h96 parameterisation of the engine must land before any core simulation of
the shipped model. PULPissimo integration remains long-term platform work.

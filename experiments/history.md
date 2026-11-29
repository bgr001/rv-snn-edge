# History

## N-MNIST: memory as the binding constraint

The first project was an event-driven SNN on the same CV32E40P core. It used
N-MNIST with 2,312 inputs, one hidden LIF layer and int8 weights. The membrane
was a 16-bit integer with beta 7/8 implemented through a Q15 table and the
`cv.mulsRN` instruction, and neurons used threshold subtraction on firing.

Hidden width 64 reached 93.85 percent integer event accuracy with 144 kB of
layer-1 weights. Hidden width 128 reached 94.95 percent but needed 289 kB, more
than the entire 256 kB scratchpad, so it was unusable on this SoC. Accuracy was
not the binding limit there; memory was.

Step shifts 7, 8 and 9, corresponding to 3.9 ms, 7.8 ms and 15.6 ms bins,
differed by only about 0.3 points, with the shorter bin slightly better. Merging
the two polarity channels cost 2.6 points and doubled the peak absolute membrane
voltage, so polarity stayed as two input channels.

Quantisation aware training kept integer accuracy within 0.1 points of float.
That became the methodological anchor: train with the arithmetic that will
actually run on the chip. A custom LIF instruction was added in the CV32E40P
decode stage, and that work later became the basis for the custom accumulate
instruction and the HWPE engine.

## DVS Gesture: building the shipped model

The first single DVS run reached 65.9 percent under the original 1 s,
first-event-anchored pipeline. Three changes carried the model to the shipped
result.

Validation selects the epoch and the seed among gate-passing runs, and the test
set is touched once at the end. The escalation rule skips a failing top-validation
seed and ships the next best passing seed. Without that rule, several results
would have been selected from clamped models.

Forty epochs was adopted after a controlled comparison. At 20 epochs the best
h80 recipe sat around 0.7552 mean best validation; at 40 epochs the same family
reached 0.7972. Hidden width 96 then reached 0.8065 mean best validation and
79.17 percent integer event test accuracy, 209 of 264 recordings, with peak
magnitude 20,285, zero clamps and about 1.6 times voltage headroom. Its 197,760
bytes of weights use 75.4 percent of the scratchpad. Hidden width 112 would fit
in arithmetic but was never run; hidden width 128 fills the scratchpad.

The 2 s window was kept for coverage rather than accuracy. Test accuracy was
flat across 1 s, 2 s and 3 s within roughly 67 to 71 percent in the screening
runs, while validation saturated by about 2 s. The tick-anchored binning fix
changed the measurement, not the accuracy. It produced 127 frames where the
legacy method produced 128, and the six-seed comparison was statistically
indistinguishable: 68.43 plus or minus 4.40 versus 67.17 plus or minus 5.52,
with a paired delta of minus 1.26 points and a 95 percent interval from minus
9.04 to plus 6.51.

## Design lessons

Seed noise is large. Three-seed validation differences below roughly 4.5 points
are not evidence, and test-mean differences below roughly 8 points are not
evidence either. A single run can look like a breakthrough for entirely random
reasons.

The hardware gate is a per-run property of the learned weight pattern, not of
width or seed label alone. The same seed at a different width is a different
draw. The escalation rule handles the rare failure cheaply, and a training-time
voltage constraint would turn the lottery into a design property if it is ever
worth the cost.

The HWPE keeps membrane state in signed 20 bit registers with four guard bits,
but clamps back to signed 16 bit before the threshold check. The extra bits
protect intermediate accumulation; they do not raise the effective membrane
limit. A real voltage improvement needs an RTL change and a matching golden
model change.

Per-class error analysis named the dominant failure mode. The shipped model's
errors clustered on mirror pairs: 8 of 9 forward-roll errors were predictions of
backward roll, and 6 of 7 right-arm counterclockwise errors were predictions of
clockwise. There was also a left and right asymmetry: right-hand wave scored 16
of 24 against 22 of 24 for left-hand wave, and right-arm counterclockwise scored
17 of 24 against 19 of 24 for left-arm counterclockwise.

Numerical drift across machines is small but real. A cluster reproduction of the
40-epoch h96 seed-2 champion differed from the local result by one test recording
and about 0.4 validation points, even though cache files and seeded random
streams matched. Same-batch reference arms are therefore used for new
comparisons.

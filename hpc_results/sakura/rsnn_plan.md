# RSNN screen pre-commit

This document fixes the protocol for the recurrent LIF experiment before any
job is submitted. No HPC job has been submitted from this plan.

The model adds a recurrent weight matrix on hidden layer 1. At every step the
hidden input is the feedforward input plus the previous hidden spike vector
multiplied by the recurrent matrix. The recurrence is trained with the existing
surrogate-gradient backpropagation through time. The integer golden model uses
the same recurrent matrix quantised at the feedforward weight scale, so the
clock-driven and event-driven paths remain comparable.

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

| Arm | Seeds | Training rule |
|---|---|---|
| Reference | 0, 1, 2 | feedforward dense h96, no recurrence |
| RSNN | 0, 1, 2 | dense h96 plus recurrent hidden matrix, --rsnn |

The recurrent matrix adds 96 times 96 equals 9216 bytes, bringing total int8
weights to 206,976 bytes, 78.9 percent of the 256 KiB scratchpad. Header export
is deferred because the current hardware path has no recurrent accumulation.

Decision rule: every seed must pass the hardware gate with zero clamps. Because
six seeds are used per arm where possible, the three-seed 4.5 point noise band
is treated as a lower bound on uncertainty. Promotion consideration requires
mean best validation above 0.7452 and a gain over the reference greater than
the applicable noise band. The test set is scored once at the end of each run
and is never used for selection.

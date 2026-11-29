# ALIF and late-readout screen

This screen tests two mechanisms from the post-RSNN ideas. They are distinct
from plain recurrence and were not covered by the rejected RSNN screen.

Adaptive LIF adds a slow adapting threshold. A spike raises the threshold by 3
integer units on a threshold of 128, and the adaptation variable decays with
beta 0.984. The variable is clamped at 64. It adds 192 bytes of state at h96 and
needs a small datapath extension, so header export is deferred.

Late readout counts output spikes only in the second half of the 2 s window.
The decision normally uses an accumulated count over the whole window, which is
time symmetric. The late counter is a cheaper way to make the readout sensitive
to order. Header export is deferred because the hardware output counters would
need a second window.

| Arm | Seeds | Flags |
|---|---|---|
| Reference | 0, 1, 2 | none |
| ALIF | 0, 1, 2 | --alif |
| Late | 0, 1, 2 | --late-readout |
| Combined | 0, 1, 2 | --alif --late-readout |

Common recipe: dense h96, window 2000 ms, tick-anchored binning, pool 4, cap 7,
beta 7/8, 20 epochs, validation subjects 9/17/20, full 264-recording test,
16-bit voltage semantics.

Local verification: the default full-data fingerprint remains 0.5035 with
max_v 11135. Tiny runs of each new flag completed with integer clock and event
agreement and gate PASS.

Decision rule: every seed must pass the hardware gate with zero clamps.
Promotion consideration requires mean best validation above the 0.7452 bar and a
gain over the same-batch reference greater than the pre-committed noise band for
three seeds, about 4.5 validation points. The test set is scored once at the end
of each run and is never used for selection. Stochastic rounding and liquid time
constants are not screened here because they need an RNG instruction and
per-neuron decay parameters respectively.

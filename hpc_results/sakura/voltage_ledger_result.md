# Voltage ledger mining result

This is item 7 in to_test.md. Saved checkpoints were parsed and paired with the
peak membrane voltage printed in their evaluation logs. For each checkpoint the
int8 W1 weights were reconstructed, then the maximum positive row sum and the
maximum sum of the top 486 positive weights per neuron were computed.

Paired checkpoints: 48.

Spearman rank correlation with measured peak voltage:

- Maximum positive row sum: 0.630.
- Maximum top-486 positive sum: 0.666.
- Top-486 sum divided by one minus beta and scaled for cap: 0.753.

The beta and cap adjusted predictor ranks runs better than raw weight sums, but
it overestimates by a median factor of about 3.1 and is not calibrated as an
absolute bound. A soft training objective built on this predictor would need a
new scale and a pre-committed target that the current evidence does not support.
The soft objective is therefore not attempted in this screening batch.

The full per-checkpoint table is in voltage_ledger.csv alongside this file.

**Verdict:** ledger mining produced a moderate ranking signal, not a design law.
This closes the mining half of item 7; the soft objective half is deferred with
reason rather than run with a guessed hyperparameter.

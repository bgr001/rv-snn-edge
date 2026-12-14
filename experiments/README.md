# Experiments

Raw stdout logs are in `logs/`. Every arm that was tried and not adopted is marked Rejected. Diagnostics and verification steps are marked separately because they are not candidate models.

| Document | Question | Outcome |
|---|---|---|
| baseline.md | 20-epoch reference recipe on the cluster | Historical reference |
| symmetry_augmentation.md | Does time reversal and flipping help mirror pairs? | Rejected |
| mixed_membrane_wide_voltage.md | Does mixed beta help once voltage is wide? | Rejected |
| reset_mode.md | Does reset-to-zero help? | Rejected |
| finer_time_bins.md | Do 3.9 ms bins help? | Rejected |
| coarser_time_bins.md | Do 15.6 ms bins help? | Rejected |
| conv32_wide_voltage.md | Does conv-32 work with wide voltage? | Rejected |
| voltage_constraint.md | Can a hard weight projection enforce the gate? | Rejected |
| voltage_ledger.md | Can peak voltage be predicted from weights? | Rejected |
| recurrent_lif.md | Does plain recurrence help? | Rejected |
| recurrent_adaptive_lif.md | Does recurrence plus adaptation help? | Rejected |
| adaptive_threshold_and_late_readout.md | Do adaptation or late readout help? | Rejected |
| final_readout.md | Does a final-window decision help? | Rejected |
| weighted_readout.md | Does time-weighted output counting help? | Rejected |
| random_crop_voting.md | Does crop training and voting help? | Rejected |
| event_augmentation.md | Do polarity inversion and temporal drift help? | Rejected |
| margin_loss.md | Does a mirror-pair margin loss help? | Rejected |
| stochastic_rounding.md | Does pseudo-stochastic decay rounding help? | Rejected |
| liquid_time_constants.md | Do spread decay rates help? | Rejected |
| mechanism_enabling_arm.md | Do long decay, no cap and a late readout help together? | Rejected |
| depth_sweep.md | Do two, three or four hidden layers help? | Rejected |
| stacked_layers.md | Does a two-layer stack help at 20 epochs? | Rejected |
| stage1_augmentation.md | Do spatial shifts and temporal jitter help? | Rejected |
| stage1_regularization.md | Do AdamW, dropout and cosine help at 40 epochs? | Rejected |
| stage1_ensemble.md | Does a checkpoint ensemble beat a single model? | Rejected |
| stage2_ensemble.md | Does a majority vote over checkpoints beat a single model? | Rejected |
| stage2_length.md | Does 64 epochs beat the 40-epoch recipe? | Promoted, not shipped |
| seed_level_power.md | How many seeds does the screen need? | Diagnostic |
| mechanism_instrumentation.md | Do the proposed mechanisms actually move? | Diagnostic |
| stage0_diagnosis.md | Is the model underfitting or overfitting? | Diagnostic |
| gate_failure_retests.md | What happens without the int16 clamp? | Diagnostic |
| firmware_verification.md | Does the C runtime match the golden model on DVS? | Passed |
| int32_membrane_model.md | Can the model and RTL use 32-bit V? | Implemented |

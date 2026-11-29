# Experiments

Each document here tests one idea from the project plan. Pre-commit and result
live together. Raw stdout logs are in `logs/`. The index below states the outcome
so a reader can see what was tried without opening every report.

| Document | Question | Outcome |
|---|---|---|
| baseline.md | Reference recipe on the cluster | **Reference arm** |
| symmetry_augmentation.md | Does time reversal and flipping help mirror pairs? | **Rejected** |
| mixed_membrane_wide_voltage.md | Does mixed beta help once voltage is wide? | **No gain** |
| reset_mode.md | Does reset-to-zero help? | **Rejected** |
| finer_time_bins.md | Do 3.9 ms bins help? | **Not promoted** |
| conv32_wide_voltage.md | Does conv-32 work with wide voltage? | **Rejected** |
| voltage_constraint.md | Can a hard weight projection enforce the gate? | **Rejected** |
| recurrent_lif.md | Does plain recurrence help? | **Rejected** |
| adaptive_threshold_and_late_readout.md | Do adaptation or late readout help? | **Level or down** |
| final_readout.md | Does a final-window decision help? | **Rejected** |
| coarser_time_bins.md | Do 15.6 ms bins help? | **Rejected** |
| weighted_readout.md | Does time-weighted output counting help? | **Level** |
| random_crop_voting.md | Does crop training and voting help? | **Level or down** |
| event_augmentation.md | Do polarity inversion and temporal drift help? | **Rejected** |
| margin_loss.md | Does a mirror-pair margin loss help? | **Collapsed** |
| recurrent_adaptive_lif.md | Does recurrence plus adaptation help? | **Rejected** |
| stochastic_rounding.md | Does pseudo-stochastic decay rounding help? | **No effect** |
| liquid_time_constants.md | Do spread decay rates help? | **Rejected** |
| voltage_ledger.md | Can peak voltage be predicted from weights? | **Moderate rank signal only** |
| firmware_verification.md | Does the C runtime match the golden model on DVS? | **Passed** |
| int32_membrane_model.md | Can the golden model represent 32-bit V? | **Software half done** |

The shipped dense h96 recipe survived every training-side challenge. The remaining
work is hardware implementation and toolchain work, not another training screen.

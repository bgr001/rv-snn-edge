# Cluster job scripts

Scripts for training arms on the shared compute cluster.

| Script | Purpose |
|---|---|
| reference.sbatch | Three h96 reference seeds with the 16-bit golden model |
| gate_h80.sbatch | h80 arms for the 32-bit membrane retests |
| gate_h96.sbatch | h96 arms for the 32-bit membrane retests |
| arm_template.sbatch | Template for a single custom arm |

Each script assumes the training code and data live under the paths in the
script. Logs are written to `runs/` beside the experiment data.

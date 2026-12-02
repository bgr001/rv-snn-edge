# Cluster job scripts

Scripts for training arms on the shared compute cluster.

| Script | Purpose |
|---|---|
| reference.sbatch | Three h96 reference seeds with the 16-bit golden model |
| gate_h80.sbatch | h80 arms for the 32-bit membrane retests |
| gate_h96.sbatch | h96 arms for the 32-bit membrane retests |
| arm_template.sbatch | Template for a single custom arm |
| mechanism_ref.sbatch | Nine-seed 40-epoch reference for the enabling comparison |
| mechanism_enabling.sbatch | Nine-seed 40-epoch arm with decay 63/64, no cap and weighted readout |
| deep2.sbatch | Nine-seed 40-epoch h96+96 stack |
| deep3.sbatch | Nine-seed 40-epoch h96+96+96 stack |
| deep4.sbatch | Nine-seed 40-epoch h96+96+96+96 stack |
| deep2.sbatch, deep3.sbatch, deep4.sbatch form the depth sweep in `experiments/depth_sweep.md` |

Each script assumes the training code and data live under the paths in the
script. Logs are written to `runs/` beside the experiment data.

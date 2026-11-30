#!/bin/bash
#SBATCH --job-name=dvs_mech_enable
#SBATCH --partition=short_mdbf
#SBATCH --qos=short_mdbf
#SBATCH --time=01:50:00
#SBATCH --array=0-8
#SBATCH --output=/cta/users/baris.gorur/dvs/train/runs/mech_enable_%a_%A.log
S=$SLURM_ARRAY_TASK_ID
WORK=/cta/users/baris.gorur/dvs/train/runs/mech_enable_seed${S}
mkdir -p "$WORK"
ln -sfn /cta/users/baris.gorur/dvs/train/data "$WORK/data"
cd "$WORK" || exit 1
/cta/users/baris.gorur/dvs/venv313/bin/python /cta/users/baris.gorur/dvs/train/train_snn_dvs.py \
  --root ./data --window-ms 2000 --epochs 40 --hidden 96 --frac-cap 0 \
  --v-bits 32 --beta-num 63 --beta-den 64 --weighted-readout \
  --seed "$S" --val-holdout 3 --val-subjects 9,17,20 --n-eval 10000

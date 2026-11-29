#!/bin/bash
#SBATCH --job-name=dvs_arm
#SBATCH --partition=short_mdbf
#SBATCH --qos=short_mdbf
#SBATCH --time=00:45:00
#SBATCH --array=0-2
#SBATCH --output=/cta/users/baris.gorur/dvs/train/runs/arm_%a_%A.log
S=$SLURM_ARRAY_TASK_ID
SEED=$S
ARM=arm
EXTRA="--v-bits 32"
WORK=/cta/users/baris.gorur/dvs/train/runs/${ARM}_seed${SEED}
mkdir -p "$WORK"
ln -sfn /cta/users/baris.gorur/dvs/train/data "$WORK/data"
cd "$WORK" || exit 1
/cta/users/baris.gorur/dvs/venv313/bin/python /cta/users/baris.gorur/dvs/train/train_snn_dvs.py \
  --root ./data --window-ms 2000 --epochs 20 --hidden 96 --frac-cap 7 \
  --seed "$SEED" --val-holdout 3 --val-subjects 9,17,20 --n-eval 10000 $EXTRA

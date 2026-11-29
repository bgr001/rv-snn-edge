#!/bin/bash
#SBATCH --job-name=dvs_ref
#SBATCH --partition=short_mdbf
#SBATCH --qos=short_mdbf
#SBATCH --time=00:45:00
#SBATCH --array=0-2
#SBATCH --output=/cta/users/baris.gorur/dvs/train/runs/ref_%a_%A.log
S=$SLURM_ARRAY_TASK_ID
WORK=/cta/users/baris.gorur/dvs/train/runs/ref_seed${S}
mkdir -p "$WORK"
ln -sfn /cta/users/baris.gorur/dvs/train/data "$WORK/data"
cd "$WORK" || exit 1
/cta/users/baris.gorur/dvs/venv313/bin/python /cta/users/baris.gorur/dvs/train/train_snn_dvs.py \
  --root ./data --window-ms 2000 --epochs 20 --hidden 96 --frac-cap 7 \
  --seed "$S" --val-holdout 3 --val-subjects 9,17,20 --n-eval 10000

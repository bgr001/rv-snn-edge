#!/bin/bash
#SBATCH --job-name=dvs_gate_h80
#SBATCH --partition=short_mdbf
#SBATCH --qos=short_mdbf
#SBATCH --time=00:45:00
#SBATCH --array=0-8
#SBATCH --output=/cta/users/baris.gorur/dvs/train/runs/gate_h80_%a_%A.log
S=$SLURM_ARRAY_TASK_ID
if [ "$S" -lt 3 ]; then SEED=$S; ARM=ref; EXTRA="--v-bits 32"; elif [ "$S" -lt 6 ]; then SEED=$((S-3)); ARM=b1516; EXTRA="--v-bits 32 --beta-num 15 --beta-den 16"; else SEED=$((S-6)); ARM=bmix; EXTRA="--v-bits 32 --beta-mix 0.5"; fi
WORK=/cta/users/baris.gorur/dvs/train/runs/gate_h80_${ARM}_seed${SEED}
mkdir -p "$WORK"
ln -sfn /cta/users/baris.gorur/dvs/train/data "$WORK/data"
cd "$WORK" || exit 1
/cta/users/baris.gorur/dvs/venv313/bin/python /cta/users/baris.gorur/dvs/train/train_snn_dvs.py \
  --root ./data --window-ms 2000 --epochs 20 --hidden 80 --frac-cap 7 \
  --seed "$SEED" --val-holdout 3 --val-subjects 9,17,20 --n-eval 10000 $EXTRA

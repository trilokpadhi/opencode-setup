#!/bin/bash
# Serves the models listed in models.ini on 1 ARC GPU for OpenCode, one at a time.
# start.sh submits this job for you. Run the two download jobs once before the first start.
#SBATCH -J open-codex-model
# 6 hours is the most the gpu partition allows. The job stops earlier when nobody uses it (see the end).
#SBATCH -p gpu
#SBATCH -w gpu-01
#SBATCH --gres=gpu:1
#SBATCH -c 8
#SBATCH --mem=48G
#SBATCH -t 06:00:00

# Stop at the first command that fails
set -e

# The model files and the container image, saved there by the download jobs
FOLDER=$HOME/open-codex
IMAGE=$FOLDER/llama-cpp-server-cuda.sqsh

# Other jobs share this node, so use a port based on the job ID
PORT=$((30000 + SLURM_JOB_ID % 10000))

# Start the server. It loads a model when OpenCode first asks for it. Only requests with the API key are answered.
echo "Starting the model server on port $PORT"
nvidia-smi --query-gpu=name,memory.used,memory.total --format=csv
export NVIDIA_VISIBLE_DEVICES=all
export NVIDIA_DRIVER_CAPABILITIES=compute,utility

srun --container-image="$IMAGE" \
     --container-mounts="$FOLDER/models:/models:ro,$FOLDER:/config:ro" \
     --container-env=NVIDIA_VISIBLE_DEVICES,NVIDIA_DRIVER_CAPABILITIES \
     /app/llama-server \
       --models-preset /config/models.ini --models-max 1 \
       --host 0.0.0.0 --port "$PORT" \
       --api-key-file /config/api-key \
       --no-ui --no-slots &
SERVER=$!

# Stop after 30 minutes without use, so the GPU is free for others.
# The server writes to the log whenever it works, so an old log means nobody is using it.
LOG=$HOME/open-codex/slurm-$SLURM_JOB_ID.out
IDLE_LIMIT=1800
while kill -0 "$SERVER" 2>/dev/null; do
  sleep 20
  IDLE=$(( $(date +%s) - $(stat -c %Y "$LOG") ))
  if [ "$IDLE" -gt "$IDLE_LIMIT" ]; then
    echo "Not used for $((IDLE_LIMIT / 60)) minutes. Stopping."
    exit 0
  fi
done
wait "$SERVER"

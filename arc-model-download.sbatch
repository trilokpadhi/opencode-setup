#!/bin/bash
# Downloads the model (35 GB) and the llama.cpp container image to ~/open-codex on ARC.
# Run it once, before the first start. It uses no GPU.
#SBATCH -J open-codex-download
#SBATCH -p gpu-short
#SBATCH -w gpu-01
#SBATCH -c 8
#SBATCH --mem=32G
#SBATCH -t 01:00:00

# Stop at the first command that fails
set -e

FOLDER=$HOME/open-codex
IMAGE=$FOLDER/llama-cpp-server-cuda.sqsh
MODEL_URL=https://huggingface.co/huihui-ai/Huihui-Qwen4-35B-A3B-abliterated-GGUF/resolve/main/unsloth/UD-Q4_K_M
MODEL_PART_1=Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf
MODEL_PART_2=Qwen4-35B-A3B-UD-Q4_K_M-00002-of-00002.gguf

mkdir -p "$FOLDER/models"
cd "$FOLDER/models"

# 1. Download both model parts at the same time. A stopped download continues where it left off.
curl -sS -L --fail --retry 5 -C - -o "$MODEL_PART_1.part" "$MODEL_URL/$MODEL_PART_1" &
DOWNLOAD_1=$!
curl -sS -L --fail --retry 5 -C - -o "$MODEL_PART_2.part" "$MODEL_URL/$MODEL_PART_2" &
DOWNLOAD_2=$!

# 2. Import the container image. Its temporary files go to this job's own staging folder.
export ENROOT_TEMP_PATH=/staging/$SLURM_JOB_ID/output
export ENROOT_CACHE_PATH=/staging/$SLURM_JOB_ID/output/cache
mkdir -p "$ENROOT_CACHE_PATH"
if [ ! -f "$IMAGE" ]; then
  enroot import -o "$IMAGE.part" "docker://ghcr.io#ggml-org/llama.cpp:server-cuda"
  mv "$IMAGE.part" "$IMAGE"
fi

# 3. Wait for the downloads and compare them with the checksums on Hugging Face
wait "$DOWNLOAD_1"
wait "$DOWNLOAD_2"
echo "Checking the model files"
sha256sum -c <<CHECKSUMS
b565fa2e0fab71d01e987948ac17048089072b2dbbf97dfa4d137088141997e0  $MODEL_PART_1.part
419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4  $MODEL_PART_2.part
CHECKSUMS
mv "$MODEL_PART_1.part" "$MODEL_PART_1"
mv "$MODEL_PART_2.part" "$MODEL_PART_2"

ls -lh "$FOLDER" "$FOLDER/models"
echo "Download finished"

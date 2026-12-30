#!/bin/bash
# Downloads Muse Glimmer 1.5 30B abliterated (8-bit, 30 GB) to ~/open-codex/models on ARC.
# Run it once. It uses no GPU.
#SBATCH -J muse-glimmer-download
#SBATCH -p gpu-short
#SBATCH -w gpu-01
#SBATCH -c 4
#SBATCH --mem=8G
#SBATCH -t 01:00:00

# Stop at the first command that fails
set -e

MODEL=Muse-Glimmer-1.5-30B-Q8_0.gguf
MODEL_URL=https://huggingface.co/huihui-ai/Huihui-Muse-Glimmer-1.5-30B-abliterated-GGUF/resolve/main/unsloth

cd "$HOME/open-codex/models"

# 1. Download the model. A stopped download continues where it left off.
curl -sS -L --fail --retry 5 -C - -o "$MODEL.part" "$MODEL_URL/$MODEL"

# 2. Compare it with the checksum on Hugging Face
echo "92d265f46155790a42f9dc5881769d24d84f335e32db5a91c81496e3952a6070  $MODEL.part" | sha256sum -c
mv "$MODEL.part" "$MODEL"

ls -lh
echo "Download finished"

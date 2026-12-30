# OpenCode with open models on a Slurm GPU

[OpenCode](https://opencode.ai) runs on your Mac. The model runs on one GPU of a Slurm cluster (ours is called ARC).

Type `opencode` in any project. The model starts by itself, and stops after 30 minutes without use.

## Setup

You need a Mac with Apple silicon and SSH key access to the cluster.

**1. Get the files and OpenCode**

```bash
git clone https://github.com/trilokpadhi/opencode-setup.git ~/Projects/open-codex
cd ~/Projects/open-codex
curl -L -o opencode.zip https://github.com/anomalyco/opencode/releases/download/v1.19.6/opencode-darwin-arm64.zip
unzip opencode.zip -d bin && rm opencode.zip
echo "YOUR-LOGIN-MACHINE" > .arc-host
```

**2. Download the models on the cluster** (once, about 70 GB, no GPU used)

```bash
HOST=$(cat .arc-host)
ssh "$HOST" 'mkdir -p ~/open-codex/models'
scp *-download.sbatch "$HOST":open-codex/
ssh "$HOST" 'cd ~/open-codex && sbatch arc-model-download.sbatch && sbatch arc-muse-glimmer-download.sbatch'
```

Each log, `~/open-codex/slurm-<job>.out`, should end with `Download finished`.

**3. Add the command**

```bash
echo 'alias opencode="$HOME/Projects/open-codex/start.sh"' >> ~/.zshrc
source ~/.zshrc
```

## Use

| Type | To |
| --- | --- |
| `opencode` | Start in the current folder |
| `opencode --continue` | Reopen the last chat |
| `/models` | Switch between Muse Glimmer 30B (stronger) and Qwen4 35B (faster) |
| `/variants` | Change the thinking level |
| `/new` | Start a new chat |
| `/exit` | Close |

To free the GPU right away, run `./stop.sh`.

Both models had their refusals removed, so `opencode.json` blocks `rm`, `sudo` and `git push`, and asks before most other commands. File edits are allowed.

## Use another Slurm cluster

1. Put its login address in `.arc-host`.
2. Change the `#SBATCH` lines at the top of the three `.sbatch` files:

   | Line | Set it to |
   | --- | --- |
   | `-p` | A partition name from `sinfo`. The server needs a GPU partition |
   | `--gres` | One GPU with about 46 GB of memory or more, for example `gpu:1` |
   | `-t` | No more than the partition's time limit |
   | `-A` | Your account. Add this line if the cluster needs one |

3. In `arc-model-download.sbatch`, change the two `/staging/...` paths to a temporary folder on that cluster.
4. Do setup step 2 again, then run `opencode`.

The cluster must allow three things: containers in Slurm (`srun --help | grep container-image` prints a line), internet access from the download job, and connections from the login machine to the GPU node.

## Add a model

1. Copy `arc-muse-glimmer-download.sbatch`, change the model name, link and checksum, and submit it.
2. Add the model to `models.ini` and `opencode.json`, with the same name in both.
3. Run `./stop.sh`, then `opencode`.

## Problems

- **`Cannot connect to API`**: wait a minute or two. The model is starting, and OpenCode retries by itself.
- **`PENDING`**: all GPUs are in use. It starts when one is free.
- **Anything else**: read the newest `~/open-codex/slurm-<job>.out` on the cluster.

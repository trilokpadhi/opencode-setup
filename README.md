# OpenCode with open models on a Slurm GPU

[OpenCode](https://opencode.ai) is a coding agent for the terminal, similar to Claude Code. Here it runs on a Mac and uses models that run on one GPU of our lab's Slurm cluster (ARC). No paid API is needed.

```
Mac: OpenCode  --->  SSH connection  --->  ARC: llama.cpp server on 1 GPU
```

Typing `opencode` asks ARC for a GPU, starts the model server, connects to it and opens OpenCode in the current folder.

## Models

| Model | Good for | Speed on an NVIDIA L40 | Thinking levels |
| --- | --- | --- | --- |
| [Muse Glimmer 1.5 30B](https://huggingface.co/huihui-ai/Huihui-Muse-Glimmer-1.5-30B-abliterated-GGUF), 8-bit (default) | Harder tasks | about 24 tokens per second | low, medium, high, xhigh |
| [Qwen4 35B](https://huggingface.co/huihui-ai/Huihui-Qwen4-35B-A3B-abliterated-GGUF), 4-bit | Quick tasks | about 60-70 tokens per second | off, low, high, xhigh |

Both are "abliterated": their refusals were removed. They are less likely to stop at a harmful request or command, so keep the permission rules below.

## Set it up

You need a Mac with Apple silicon, and SSH key access to a Slurm cluster whose GPU node has internet access and can run containers (enroot and pyxis). The jobs use the partitions `gpu-short` and `gpu` and the node `gpu-01`. On another cluster, change these at the top of the `.sbatch` files.

### 1. Get the files and OpenCode

```bash
git clone https://github.com/trilokpadhi/opencode-setup.git ~/Projects/open-codex
cd ~/Projects/open-codex

# OpenCode 1.19.6 goes in the bin folder
curl -L -o opencode.zip https://github.com/anomalyco/opencode/releases/download/v1.19.6/opencode-darwin-arm64.zip
unzip opencode.zip -d bin
rm opencode.zip

# The address of your cluster's login machine
echo "YOUR-LOGIN-MACHINE" > .arc-host
```

### 2. Download the models on ARC

This is needed once. It downloads about 65 GB of models and a 4 GB container image into `~/open-codex` on ARC, without using a GPU.

```bash
ARC=$(cat .arc-host)
ssh "$ARC" 'mkdir -p ~/open-codex/models'
scp arc-model-download.sbatch arc-muse-glimmer-download.sbatch "$ARC":open-codex/
ssh "$ARC" 'cd ~/open-codex && sbatch arc-model-download.sbatch && sbatch arc-muse-glimmer-download.sbatch'
```

Check them with `ssh "$ARC" 'squeue -u $USER'`. When they are gone from the list, each log (`~/open-codex/slurm-<job>.out`) should end with `Download finished`.

### 3. Add the `opencode` command

```bash
echo 'alias opencode="$HOME/Projects/open-codex/start.sh"' >> ~/.zshrc
source ~/.zshrc
```

### 4. VS Code (optional)

Install the official extension with `code --install-extension sst-dev.opencode`. Its shortcuts clash with the Claude Code extension, so we use these instead. Run **Preferences: Open Keyboard Shortcuts (JSON)** and add them inside the list:

```json
{ "key": "cmd+alt+e", "command": "opencode.openTerminal" },
{ "key": "cmd+alt+n", "command": "opencode.openNewTerminal" },
{ "key": "cmd+alt+a", "command": "opencode.addFilepathToTerminal" },
{ "key": "cmd+escape", "command": "-opencode.openTerminal" },
{ "key": "cmd+shift+escape", "command": "-opencode.openNewTerminal" },
{ "key": "cmd+alt+k", "command": "-opencode.addFilepathToTerminal" }
```

| Keys | Action |
| --- | --- |
| Cmd+Option+E | Open OpenCode, or go back to it |
| Cmd+Option+N | New session |
| Cmd+Option+A | Add the current file and selected lines |

## Use it

```bash
cd ~/Projects/my-project
opencode
```

| In OpenCode | What it does |
| --- | --- |
| `/models` | Change the model. Only one is on the GPU at a time, so the next message waits while it loads |
| `/variants` or Ctrl+T | Change the thinking level |
| Tab | Switch between Plan (no edits) and Build |
| `/new` | Start a new chat. Best for each new task |
| `/compact` | Summarize a long chat to free up space. This also happens by itself at about 103,000 tokens |
| `/exit` | Close OpenCode. `opencode --continue` reopens the last chat |

## Stop it

You don't have to. The model stops by itself after 30 minutes without use, which frees the GPU. If OpenCode is still open, your next message starts it again. That takes about a minute when a GPU is free, and OpenCode shows `Cannot connect to API` while it retries.

To free the GPU right away:

```bash
~/Projects/open-codex/stop.sh
```

One job can run for at most 6 hours, the limit of the `gpu` partition. After that, your next message starts a new one. To change the 30 minutes, edit `IDLE_LIMIT` in `arc-model-server.sbatch`.

## Permissions

The rules are in `opencode.json` and apply in every project:

- Editing files, `ls`, `git status` and `git diff`: allowed
- `rm`, `sudo` and `git push`: blocked, even with `opencode --auto`
- Any other command: OpenCode asks first

A project can have its own `opencode.json` with different rules. Restart OpenCode after changing a rule.

## Add another model

1. Copy `arc-muse-glimmer-download.sbatch`. Change the job name, model name, link and checksum, then submit it on ARC.
2. Add the model to `models.ini`.
3. Add it to `opencode.json` with the same name.
4. Run `stop.sh`, then `opencode`.

An L40 has 46 GB, so choose a model file of about 35 GB or less to leave room for long chats.

## Files

| File | What it does |
| --- | --- |
| `start.sh` | Submits the ARC job if needed, connects, opens OpenCode, and reconnects or starts a new job when needed |
| `stop.sh` | Cancels the ARC job and closes the connection |
| `arc-model-server.sbatch` | The Slurm job that runs the models |
| `models.ini` | The models ARC can load, with their settings |
| `arc-model-download.sbatch` | One-time download of Qwen4 and the llama.cpp container image |
| `arc-muse-glimmer-download.sbatch` | One-time download of Muse Glimmer |
| `opencode.json` | OpenCode settings: models, thinking levels and permissions |
| `.vscode/tasks.json` | Starts OpenCode with Cmd+Shift+B in this folder |

Not on GitHub: `bin/` (the OpenCode program), `.arc-host` (the login address), `.keeper` (which OpenCode window looks after the connection) and `.api-key` (a private key that `start.sh` makes on the first start).

## If something fails

- **`Cannot connect to API`**: wait a minute or two. `start.sh` is reconnecting or starting the model again, and OpenCode retries by itself. If it takes longer, all GPUs are probably in use. Check with `squeue -p gpu` on ARC.
- **The job stays `PENDING`**: the reason is on the same line. `Resources` or `Priority` means it is waiting for a GPU.
- **The job stopped**: `start.sh` prints the end of its log. The full log is `~/open-codex/slurm-<job>.out` on ARC.
- **Settings don't change**: OpenCode reads them only when it starts. Reloading the VS Code window is not enough.

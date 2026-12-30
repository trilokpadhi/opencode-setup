#!/bin/bash
# Starts the model on ARC if it isn't running, connects to it, then opens OpenCode
# in the folder you are in.
# Usage: cd ~/Projects/my-project && ~/Projects/open-codex/start.sh

# The address of the ARC login machine, kept in a file that is not on GitHub
ARC=$(cat "$(dirname "$0")/.arc-host") || exit 1
LOCAL_PORT=18080
JOB_NAME=open-codex-model
START_FOLDER=$PWD

cd "$(dirname "$0")" || exit 1
SETUP_FOLDER=$PWD

# All ssh commands share one connection, so you log in at most once
SSH_OPTIONS=(-o ControlMaster=auto -o ControlPath="$HOME/.ssh/oc-%C" -o ControlPersist=yes)
# Send a small message every 15 seconds, so an idle connection is not dropped
SSH_OPTIONS+=(-o ServerAliveInterval=15 -o ServerAliveCountMax=3)
# -T: no terminal, so the job ID comes back as plain text
arc() { ssh -T "${SSH_OPTIONS[@]}" "$ARC" "$@"; }

# Make a private API key the first time
if [ ! -s .api-key ]; then
  (umask 077; openssl rand -hex 32 > .api-key)
fi

# The key goes to curl through stdin, so it never shows in the process list
model_answers() {
  echo "header = \"Authorization: Bearer $(cat .api-key)\"" |
    curl -s -f -m 5 -o /dev/null -K - "http://127.0.0.1:$LOCAL_PORT/v1/models"
}

# Use the job that is already there, or submit a new one. Prints the job ID.
# The lock makes sure that two OpenCode windows never submit two jobs.
start_job() {
  arc 'umask 077; mkdir -p ~/open-codex && cat > ~/open-codex/api-key' < .api-key || return 1
  arc 'cat > ~/open-codex/arc-model-server.sbatch' < arc-model-server.sbatch || return 1
  arc 'cat > ~/open-codex/models.ini' < models.ini || return 1
  arc "cd ~/open-codex && flock submit.lock sh -c '
    squeue -h -u \$USER -n $JOB_NAME -t PENDING,RUNNING -o %i | grep . ||
    sbatch --parsable arc-model-server.sbatch' | head -n 1"
}

# Forward a port on this Mac to the model server. Usage: connect JOB NODE
connect() {
  ssh "${SSH_OPTIONS[@]}" -O exit "$ARC" 2>/dev/null
  ssh -f -N -o ExitOnForwardFailure=yes "${SSH_OPTIONS[@]}" \
    -L "127.0.0.1:$LOCAL_PORT:$2:$((30000 + $1 % 10000))" "$ARC" 2>/dev/null
}

# Runs while OpenCode is open. Connects again if the connection drops, and starts
# a new job if the old one ended and OpenCode needs the model again.
keep_connected() {
  SSH_OPTIONS+=(-o BatchMode=yes -o ConnectTimeout=10)
  while sleep 5; do
    # With several OpenCode windows, only one of them does this
    KEEPER=$(cat .keeper)
    if [ "$KEEPER" != $$ ] && kill -0 "$KEEPER"; then continue; fi
    echo $$ > .keeper

    if model_answers || model_answers; then continue; fi

    # Job ID, state and node, for example: 5219 RUNNING gpu-01
    JOB_INFO=$(arc "squeue -h -u \$USER -n $JOB_NAME -t PENDING,RUNNING -o '%i %T %N' | head -n 1") || continue
    read -r JOB STATE NODE <<< "$JOB_INFO"
    if [ -z "$JOB" ]; then
      # No job: wait here until OpenCode sends a message, then start one
      ssh "${SSH_OPTIONS[@]}" -O exit "$ARC"
      nc -l -w 1 127.0.0.1 "$LOCAL_PORT" && start_job
    elif [ "$STATE" = RUNNING ]; then
      connect "$JOB" "$NODE"
    fi
  done
}

if ! model_answers; then
  echo $$ > .keeper
  # Close any old connection, for example after the laptop slept
  ssh "${SSH_OPTIONS[@]}" -O exit "$ARC" 2>/dev/null

  echo "Connecting to ARC"
  JOB=$(start_job) || exit 1
  echo "ARC job: $JOB"

  LAST_STATUS=""
  until model_answers; do
    # State, node and reason, for example: RUNNING gpu-01 None
    JOB_INFO=$(arc "squeue -h -j $JOB -o '%T %N %r' 2>/dev/null; true") || exit 1
    if [ -z "$JOB_INFO" ]; then
      echo "The ARC job stopped. End of its log:"
      arc "tail -n 25 ~/open-codex/slurm-$JOB.out"
      exit 1
    fi

    if [ "$JOB_INFO" != "$LAST_STATUS" ]; then
      echo "$(date +%H:%M:%S)  $JOB_INFO"
      LAST_STATUS=$JOB_INFO
    fi

    read -r STATE NODE REASON <<< "$JOB_INFO"
    if [ "$STATE" = RUNNING ]; then
      connect "$JOB" "$NODE"
    fi
    sleep 5
  done
fi

echo "The model is ready. Opening OpenCode in $START_FOLDER"
export OPENCODE_CONFIG="$SETUP_FOLDER/opencode.json"
keep_connected > /dev/null 2>&1 < /dev/null &
KEEP_CONNECTED=$!
cd "$START_FOLDER" || exit 1
"$SETUP_FOLDER/bin/opencode" "$@"
pkill -P "$KEEP_CONNECTED"
kill "$KEEP_CONNECTED"
echo "The model stops by itself after 30 minutes without use. To free the GPU now: $SETUP_FOLDER/stop.sh"

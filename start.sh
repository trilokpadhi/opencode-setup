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

# While OpenCode is open: if the connection drops, find the running job and connect again
keep_connected() {
  while sleep 5; do
    if ! ssh "${SSH_OPTIONS[@]}" -O check "$ARC"; then
      # Job ID and node, for example: 5219 gpu-01
      JOB_INFO=$(ssh -T -o BatchMode=yes -o ConnectTimeout=10 -o ControlPath=none "$ARC" \
        "squeue -h -u \$USER -n $JOB_NAME -t RUNNING -o '%i %N' | head -n 1")
      if [ -n "$JOB_INFO" ]; then
        read -r JOB NODE <<< "$JOB_INFO"
        PORT=$((30000 + JOB % 10000))
        ssh -f -N -o BatchMode=yes -o ConnectTimeout=10 -o ExitOnForwardFailure=yes "${SSH_OPTIONS[@]}" \
          -L "127.0.0.1:$LOCAL_PORT:$NODE:$PORT" "$ARC"
      fi
    fi
  done
}

# Make a private API key the first time
if [ ! -s .api-key ]; then
  (umask 077; openssl rand -hex 32 > .api-key)
fi

# The key goes to curl through stdin, so it never shows in the process list
model_answers() {
  echo "header = \"Authorization: Bearer $(cat .api-key)\"" |
    curl -s -f -m 5 -o /dev/null -K - "http://127.0.0.1:$LOCAL_PORT/v1/models"
}

if ! model_answers; then
  # Close any old connection, for example after the laptop slept
  ssh "${SSH_OPTIONS[@]}" -O exit "$ARC" 2>/dev/null

  echo "Connecting to ARC"
  arc 'umask 077; mkdir -p ~/open-codex && cat > ~/open-codex/api-key' < .api-key || exit 1

  # Use the job that is already there, or submit a new one
  JOB=$(arc "squeue -h -u \$USER -n $JOB_NAME -o %i | head -n 1") || exit 1
  if [ -z "$JOB" ]; then
    arc 'cat > ~/open-codex/arc-model-server.sbatch' < arc-model-server.sbatch || exit 1
    arc 'cat > ~/open-codex/models.ini' < models.ini || exit 1
    JOB=$(arc 'cd ~/open-codex && sbatch --parsable arc-model-server.sbatch') || exit 1
  fi
  echo "ARC job: $JOB"

  CONNECTED=no
  LAST_STATUS=""
  until model_answers; do
    # State, node and reason, for example: RUNNING gpu-01 None
    JOB_INFO=$(arc "squeue -h -j $JOB -o '%T %N %r' 2>/dev/null; true") || exit 1
    LOG_LINE=$(arc "tail -n 1 ~/open-codex/slurm-$JOB.out 2>/dev/null; true")
    if [ -z "$JOB_INFO" ]; then
      echo "The ARC job stopped. End of its log:"
      arc "tail -n 25 ~/open-codex/slurm-$JOB.out"
      exit 1
    fi

    if [ "$JOB_INFO $LOG_LINE" != "$LAST_STATUS" ]; then
      echo "$(date +%H:%M:%S)  $JOB_INFO  $LOG_LINE"
      LAST_STATUS="$JOB_INFO $LOG_LINE"
    fi

    # Once the job runs, forward a port on this Mac to the model server
    if [ "$CONNECTED" = no ] && [[ "$JOB_INFO" == RUNNING* ]]; then
      NODE=$(echo "$JOB_INFO" | awk '{print $2}')
      PORT=$((30000 + JOB % 10000))
      ssh "${SSH_OPTIONS[@]}" -O forward -L "127.0.0.1:$LOCAL_PORT:$NODE:$PORT" "$ARC" || exit 1
      CONNECTED=yes
    fi
    sleep 10
  done
fi

echo "The model is ready. Opening OpenCode in $START_FOLDER"
cd "$START_FOLDER" || exit 1
export OPENCODE_CONFIG="$SETUP_FOLDER/opencode.json"
keep_connected > /dev/null 2>&1 < /dev/null &
KEEP_CONNECTED=$!
"$SETUP_FOLDER/bin/opencode" "$@"
kill "$KEEP_CONNECTED"
echo "The model keeps its GPU for up to 3 hours. To free it now: $SETUP_FOLDER/stop.sh"

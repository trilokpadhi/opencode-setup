#!/bin/bash
# Stops the model on ARC (frees the GPU) and closes the connection.
# The address of the ARC login machine, kept in a file that is not on GitHub
ARC=$(cat "$(dirname "$0")/.arc-host") || exit 1
SSH_OPTIONS=(-o ControlMaster=auto -o ControlPath="$HOME/.ssh/oc-%C" -o ControlPersist=yes)

ssh "${SSH_OPTIONS[@]}" "$ARC" 'scancel -u $USER -n open-codex-model' && echo "Stopped the model on ARC"
ssh "${SSH_OPTIONS[@]}" -O exit "$ARC" 2>/dev/null

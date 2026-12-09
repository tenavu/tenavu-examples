#!/bin/sh
# Writes the log of each application to logs/<service>.log (what `docker compose logs` holds now),
# so they can be opened in an editor, kept with a bug report or read by follow.sh --logs logs.
#   save-logs.sh [dir]     default: layers/logs
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
dir=${1:-$here/logs}
mkdir -p "$dir"
for service in orders-exp-api orders-prc-api orders-sys-api; do
  docker compose -f "$here/compose.yaml" logs --no-log-prefix "$service" > "$dir/$service.log" 2>&1
  echo "$dir/$service.log"
done

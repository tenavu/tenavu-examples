#!/bin/sh
# Follows one record through the three layers: every line of the three applications that carries
# the correlation id (or the business key) you give, in time order, one line for each event.
#   follow.sh <correlation-id | business-key> [--json] [--logs <dir>]
# Reads `docker compose logs` of the three services, or, with --logs, the files <dir>/<service>.log
# that scripts/save-logs.sh wrote. --json prints the events whole, as the applications wrote them.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
exec python3 -I "$here/follow.py" "$@"

#!/bin/sh
# The events of one application, one per line, as the application wrote them (JSON after the name
# of the logger). Without -f it prints what is there and stops.
#   logs.sh <exp|prc|sys> [-f]
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
case ${1:-} in
  exp|prc|sys) service="orders-${1}-api" ;;
  *) echo "usage: logs.sh <exp|prc|sys> [-f]" >&2; exit 2 ;;
esac
follow=""; [ "${2:-}" = "-f" ] && follow="--follow"
docker compose -f "$here/compose.yaml" logs --no-log-prefix $follow "$service" | grep --line-buffered -E '\] tenavu\.(logger[^ :]*|audit): '

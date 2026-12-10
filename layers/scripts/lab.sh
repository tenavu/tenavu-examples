#!/bin/sh
# Calls each coverage case through the experience API, with a correlation id of its own.
#   EXP_URL=https://... sh lab.sh [case...]
set -eu
base=${EXP_URL:-http://localhost:8091/api}
base=${base%/api}
run=$(date +%H%M%S)
[ $# -gt 0 ] || set -- levels foreach parallel-foreach object-store choice-async retry vm
for c in "$@"; do
  printf '%-18s lab-%s-%s HTTP %s\n' "$c" "$c" "$run" "$(curl -s -m 30 -o /dev/null -w '%{http_code}' -X POST "$base/lab/$c" -H 'Content-Length: 0' -H "X-Correlation-ID: lab-$c-$run" -H 'client_id: demo-client')"
done

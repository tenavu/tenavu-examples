#!/bin/sh
# Times each variant of bench.xml on a running standalone Mule CE (BASE, default http://127.0.0.1:8081),
# one request at a time. Prints the mean and the 50th and 95th percentiles in milliseconds, as JSON lines.
#   sh run.sh <label> <path...>
set -eu
base=${BASE:-http://127.0.0.1:8081}
label=$1; shift
for p in "$@"; do ab -k -q -n "${WARMUP:-3000}" -c 1 "$base/$p" >/dev/null 2>&1; done
# Three interleaved rounds, so that a slow moment of the machine does not fall on one variant only.
for round in 1 2 3; do
  for p in "$@"; do
    ab -k -n "${REQUESTS:-5000}" -c 1 -e /tmp/bench.csv "$base/$p" 2>/dev/null |
      awk -v l="$label" -v p="$p" -v r="$round" -v csv=/tmp/bench.csv '
        /^Time per request/ && !m {m=$4}
        END {while ((getline line < csv) > 0) {split(line,a,","); if (a[1]==50) p50=a[2]; if (a[1]==95) p95=a[2]}
             printf "{\"label\":\"%s\",\"path\":\"%s\",\"round\":%s,\"mean\":%s,\"p50\":%s,\"p95\":%s}\n", l,p,r,m,p50,p95}'
  done
done

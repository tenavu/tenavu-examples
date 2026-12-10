#!/bin/sh
# Runs the scenarios of the three-layer example against the experience API (localhost:8091) and, for
# each, saves the response and the trail of its correlation id in out/<scenario>/ and prints both.
#   scenarios.sh                run all of them
#   scenarios.sh 03-not-found   run one (or several), by name
# Every scenario chooses its own correlation id, so the three applications' logs hold its whole trail.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out="$here/../out"
base=${EXP_URL:-http://localhost:8091/api}
run_id=$(date +%H%M%S)

all="01-success 02-invalid-input 02b-unknown-route 03-not-found 04-backend-401 04b-declined 05-timeout 06a-scatter-same 06b-scatter-different 07-composite-partial 08-consumer-failure 09-own-handler"

# call <scenario> <method> <path> [json body]: one request with a correlation id of its own.
call() {
  name=$1; method=$2; path=$3; body=${4:-}
  cid="${name%%-*}-${run_id}"
  dir="$out/$name"; mkdir -p "$dir"
  echo "== $name  ($method $path)  correlation id $cid"
  if [ -n "$body" ]; then
    curl -s -m 30 -o "$dir/response.body" -D "$dir/response.headers" -w '%{http_code}' -X "$method" "$base$path" \
      -H 'Content-Type: application/json' -H "X-Correlation-ID: $cid" -H 'client_id: demo-client' -d "$body" > "$dir/status"
  else
    # CloudHub's ingress answers 411 to a POST with neither a body nor a length.
    length=; [ "$method" = GET ] || length='Content-Length: 0'
    curl -s -m 30 ${length:+-H "$length"} -o "$dir/response.body" -D "$dir/response.headers" -w '%{http_code}' -X "$method" "$base$path" \
      -H "X-Correlation-ID: $cid" -H 'client_id: demo-client' > "$dir/status"
  fi
  echo "$cid" > "$dir/correlation_id"
  echo "-- response: HTTP $(cat "$dir/status")"
  python3 -I -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1])), indent=2))' "$dir/response.body" 2>/dev/null || cat "$dir/response.body"
  echo
  # The consumer and the audit lines come a moment after the answer.
  sleep "${TRAIL_WAIT:-3}"
  sh "$here/follow.sh" "$cid" > "$dir/trail.txt" 2>&1 || true
  sh "$here/follow.sh" "$cid" --json > "$dir/events.jsonl" 2>/dev/null || true
  echo "-- trail (follow.sh $cid):"
  cat "$dir/trail.txt"
  echo
}

order='{"orderId":"%s","customerId":"CUS-501","amount":49.90,"currency":"GBP","cardToken":"%s","email":"ada.lovelace@example.com"}'
mk() { printf "$order" "$1" "$2"; }

scenario() {
  case $1 in
    01-success)            call "$1" POST /orders "$(mk ORD-10001 tok_ok)" ;;
    02-invalid-input)      call "$1" POST /orders '{"orderId":"not-an-order","customerId":"CUS-501","amount":-5,"currency":"JPY","cardToken":"tok_ok","email":"ada.lovelace@example.com"}' ;;
    02b-unknown-route)     call "$1" GET /invoices/INV-1 ;;
    03-not-found)          call "$1" GET /orders/ORD-MISSING3 ;;
    04-backend-401)        call "$1" POST /orders "$(mk ORD-10004 tok_unauthorised)" ;;
    04b-declined)          call "$1" POST /orders "$(mk ORD-10041 tok_declined)" ;;
    05-timeout)            call "$1" POST /orders "$(mk ORD-10005 tok_timeout)" ;;
    06a-scatter-same)      call "$1" GET '/orders/ORD-MISSING6/summary?shipmentId=missing-ship&customerId=missing-cus' ;;
    06b-scatter-different) call "$1" GET '/orders/ORD-10006/summary?shipmentId=missing-ship&customerId=boom-cus' ;;
    07-composite-partial)  call "$1" POST '/orders/ORD-10007/sync?scenario=partial' ;;
    08-consumer-failure)   call "$1" POST /orders "$(mk ORD-SHIPFAIL1 tok_ok)" ;;
    09-own-handler)        call "$1" POST /orders/ORD-SHIPPED1/cancel ;;
    *) echo "unknown scenario $1; known: $all" >&2; exit 2 ;;
  esac
}

# Every run starts clean, so check.py never reads the evidence of an earlier build (after a partial run it
# fails on the scenarios not run).
rm -rf "$out"
if [ $# -eq 0 ]; then set -- $all; fi
for s in "$@"; do scenario "$s"; done

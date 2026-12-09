"""The gate of the three-layer example (ADR-009): reads what scenarios.sh saved in out/ and the logs of the
three applications, and checks each scenario against what the contract says.

  uv run --with jsonschema python layers/scripts/check.py        (after scenarios.sh and fetch-contract.sh)

For every scenario: the status the client gets, one `error` event for each layer that handled the failure,
the events and the problem body valid against the schemas of tenavu-contract, and no planted sensitive
value in a response or an event. Every scenario must have run. A known gap (GAPS) is the exact result seen where the contract says another:
it is reported, not hidden, and does not fail the run; the contract's own result is reported as FIXED and
fails it, so that the list is kept honest.
"""
import glob
import json
import os
import sys

from jsonschema import Draft202012Validator

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "out")
CONTRACT = os.path.join(HERE, "..", "..", ".build", "contract")
LAYERS = ["orders-exp-api", "orders-prc-api", "orders-sys-api"]

# Values the requests and the backends plant. SECRETS (a credential, a card number, an e-mail) must be in no
# response and no event: the data policy masks them. DETAILS (a stack trace, an internal error text) may be
# in the log, in `tenavu.upstream.body`, which is how the error is found, but never in a response.
SECRETS = ["sk_live_FAKE0000000000", "4111111111111111", "ada.lovelace@example.com", "ada@example.com"]
DETAILS = ["IllegalStateException", "ArrayIndexOutOfBounds", "insufficient_funds",
           "Auth.java", "Records.java", "Shipping.java"]

# scenario -> (status the client gets, {service: number of `error` events of that service})
EXPECT = {
    "01-success":            (201, {}),
    "02-invalid-input":      (400, {"orders-exp-api": 1}),
    "02b-unknown-route":     (404, {"orders-exp-api": 1}),
    "03-not-found":          (404, {"orders-exp-api": 1, "orders-prc-api": 1, "orders-sys-api": 1}),
    "04-backend-401":        (502, {"orders-exp-api": 1, "orders-prc-api": 1, "orders-sys-api": 1}),
    "04b-declined":          (422, {"orders-exp-api": 1, "orders-prc-api": 1, "orders-sys-api": 1}),
    "05-timeout":            (504, {"orders-exp-api": 1, "orders-prc-api": 1, "orders-sys-api": 1}),
    "06a-scatter-same":      (404, {"orders-exp-api": 1, "orders-prc-api": 1, "orders-sys-api": 3}),
    "06b-scatter-different": (502, {"orders-exp-api": 1, "orders-prc-api": 1, "orders-sys-api": 2}),
    "07-composite-partial":  (200, {"orders-sys-api": 1}),
    "08-consumer-failure":   (201, {"orders-prc-api": 1, "orders-sys-api": 1}),
    "09-own-handler":        (409, {"orders-exp-api": 1, "orders-prc-api": 1}),
}

# One correlation id has to reach every layer: (service, trace_point) pairs the trail must hold.
THROUGH = [("orders-exp-api", "server.start"), ("orders-prc-api", "server.start"), ("orders-sys-api", "server.start")]
REQUIRED = {
    "01-success": THROUGH + [("orders-prc-api", "producer.send"), ("orders-prc-api", "consumer.start")],
    "08-consumer-failure": THROUGH + [("orders-prc-api", "consumer.start")],
}
for _name in ("03-not-found", "04-backend-401", "04b-declined", "05-timeout", "06a-scatter-same",
              "06b-scatter-different", "07-composite-partial", "09-own-handler"):
    REQUIRED[_name] = THROUGH

# What the contract (section 3) says and the connectors do not do yet, seen on the SNAPSHOTs of
# 2026-12-09: a 409 or 422 reaches the HTTP connector's caller as MULE:UNKNOWN, and tenavu-errors
# answers 500. Each entry is the exact result seen today (status, error events): every other check
# still applies, and any other result is a failure or, when it is the contract's, FIXED.
GAPS = {
    "04b-declined": ((502, {"orders-exp-api": 1, "orders-prc-api": 1, "orders-sys-api": 1}),
                     "a 422 from below is MULE:UNKNOWN and is answered 500 (then 502 above), not 422"),
    "09-own-handler": ((500, {"orders-exp-api": 2, "orders-prc-api": 1}),
                       "a 409 from below is MULE:UNKNOWN and is answered 500, with two error events in exp"),
}

fails = 0


def say(kind, name, text):
    print("%-9s %-22s %s" % (kind, name, text))


def load(name):
    d = os.path.join(OUT, name)
    status = int(open(os.path.join(d, "status")).read())
    body = open(os.path.join(d, "response.body"), encoding="utf-8").read()
    events = [json.loads(l) for l in open(os.path.join(d, "events.jsonl"), encoding="utf-8")]
    return status, body, events


def main():
    global fails
    ev = Draft202012Validator(json.load(open(os.path.join(CONTRACT, "log-event.schema.json"))))
    pr = Draft202012Validator(json.load(open(os.path.join(CONTRACT, "problem.schema.json"))))
    names = sorted(EXPECT)
    for name in names:
        if not os.path.exists(os.path.join(OUT, name, "events.jsonl")):
            say("FAIL", name, "not run: run scenarios.sh")
            fails += 1
            continue
        status, body, events = load(name)
        want_status, want_errors = EXPECT[name]
        got = {s: sum(1 for e in events if e["service.name"] == s and e.get("tenavu.trace_point") == "error") for s in LAYERS}
        found = {s: n for s, n in got.items() if n}
        gap = GAPS.get(name)
        if gap and (status, found) == gap[0]:
            want_status, want_errors = gap[0]
        problems = []
        if status != want_status:
            problems.append("status %s, expected %s" % (status, want_status))
        for s in LAYERS:
            if got[s] != want_errors.get(s, 0):
                problems.append("%s wrote %d error event(s), expected %d" % (s, got[s], want_errors.get(s, 0)))
        if not events:
            problems.append("no events: the trail of the correlation id is empty")
        seen = {(e["service.name"], e.get("tenavu.trace_point")) for e in events}
        for pair in REQUIRED.get(name, []):
            if pair not in seen:
                problems.append("%s has no %s with the correlation id" % pair)
        broken = [e for e in events if list(ev.iter_errors(e))]
        if broken:
            problems.append("%d event(s) invalid against log-event.schema.json" % len(broken))
        if status >= 400:
            try:
                if list(pr.iter_errors(json.loads(body))):
                    problems.append("response body invalid against problem.schema.json")
            except ValueError:
                problems.append("response body is not JSON")
        in_events = "\n".join(json.dumps(e) for e in events)
        leaked = [p for p in SECRETS if p in body or p in in_events] + [p for p in DETAILS if p in body]
        if leaked:
            problems.append("planted value(s) where they must not be: %s" % ", ".join(leaked))
        if problems:
            say("FAIL", name, "; ".join(problems))
            fails += 1
        elif gap and (status, found) == gap[0]:
            say("KNOWN-GAP", name, gap[1])
        elif gap:
            say("FIXED", name, "the gap no longer exists: take it out of GAPS (" + gap[1] + ")")
            fails += 1
        else:
            say("PASS", name, "status %s, error events %s, %d events valid" % (status, found or "none", len(events)))
    sys.exit(1 if fails else 0)


main()

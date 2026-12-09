"""The gate of the three-layer example (ADR-009): reads what scenarios.sh saved in out/ and the logs of the
three applications, and checks each scenario against what the contract says.

  uv run --with jsonschema python layers/scripts/check.py        (after scenarios.sh and fetch-contract.sh)

For every scenario: the status the client gets, one `error` event for each layer that handled the failure,
the events and the problem body valid against the schemas of tenavu-contract, and no planted sensitive
value in a response or an event. A scenario the contract says should give another result than the one seen
is a KNOWN-GAP (listed in GAPS, with where it was found): it is reported, not hidden, and does not fail the
run. A gap that stops existing is reported as FIXED and fails the run, so that the list is kept honest.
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
SECRETS = ["sk_live_FAKE0000000000", "4111111111111111", "hunter2-FAKE", "ada.lovelace@example.com"]
DETAILS = ["NullPointerException", "IllegalStateException", "ArrayIndexOutOfBounds", "insufficient_funds",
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

# What the contract (section 3) says and the connectors do not do yet, seen on the SNAPSHOTs of
# 2026-12-09: a 409 or 422 reaches the HTTP connector's caller as MULE:UNKNOWN, and tenavu-errors
# answers 500 instead of passing the status up.
GAPS = {
    "04b-declined": "a 422 from below is MULE:UNKNOWN and is answered 500 (then 502 above), not 422",
    "09-own-handler": "a 409 from below is MULE:UNKNOWN and is answered 500, and the experience layer writes two error events",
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
    names = sorted(n for n in os.listdir(OUT) if n in EXPECT)
    if not names:
        sys.exit("nothing in out/: run scenarios.sh first")
    for name in names:
        status, body, events = load(name)
        want_status, want_errors = EXPECT[name]
        problems = []
        if status != want_status:
            problems.append("status %s, the contract says %s" % (status, want_status))
        got = {s: sum(1 for e in events if e["service.name"] == s and e.get("tenavu.trace_point") == "error") for s in LAYERS}
        for s in LAYERS:
            if got[s] != want_errors.get(s, 0):
                problems.append("%s wrote %d error event(s), expected %d" % (s, got[s], want_errors.get(s, 0)))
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
        if name in GAPS:
            if problems:
                say("KNOWN-GAP", name, GAPS[name])
            else:
                say("FIXED", name, "the gap no longer exists: take it out of GAPS (" + GAPS[name] + ")")
                fails += 1
        elif problems:
            say("FAIL", name, "; ".join(problems))
            fails += 1
        else:
            say("PASS", name, "status %s, error events %s, %d events valid" % (status, {k: v for k, v in got.items() if v} or "none", len(events)))
    sys.exit(1 if fails else 0)


main()

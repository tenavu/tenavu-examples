"""Follow one correlation id (or business key) through the three layers of the example."""
import json
import os
import subprocess
import sys

SERVICES = ["orders-exp-api", "orders-prc-api", "orders-sys-api"]
LAYER = {"orders-exp-api": "exp", "orders-prc-api": "prc", "orders-sys-api": "sys"}


def lines_of(service, logs_dir):
    if logs_dir:
        with open(os.path.join(logs_dir, service + ".log"), encoding="utf-8") as f:
            return f.read().splitlines()
    compose = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "compose.yaml")
    out = subprocess.run(["docker", "compose", "-f", compose, "logs", "--no-log-prefix", service],
                         capture_output=True, text=True, check=True)
    return out.stdout.splitlines()


def events(lines):
    """The JSON event of each line the connectors wrote: after "tenavu.logger...: " or "tenavu.audit: "."""
    for line in lines:
        marker = line.find(" tenavu.")
        if marker < 0:
            continue
        brace = line.find("{", marker)
        if brace < 0:
            continue
        try:
            yield json.loads(line[brace:])
        except ValueError:
            continue


def label(e):
    point = e.get("tenavu.trace_point") or ("audit" if e.get("otel.event.name") == "tenavu.audit" else "?")
    bits = []
    if e.get("otel.event.name") and point != "audit":
        bits.append(e["otel.event.name"])
    if e.get("server.service.name"):
        bits.append("-> " + e["server.service.name"])
    if e.get("http.response.status_code") is not None:
        bits.append("status=%s" % e["http.response.status_code"])
    if e.get("error.type"):
        bits.append("error=%s" % e["error.type"])
    if e.get("tenavu.problem.type"):
        bits.append("problem=%s" % e["tenavu.problem.type"].replace("urn:tenavu:problem:", ""))
    if e.get("tenavu.outcome") and point != "audit":
        bits.append("outcome=%s" % e["tenavu.outcome"])
    if e.get("tenavu.duration_ms") is not None:
        bits.append("%sms" % e["tenavu.duration_ms"])
    if point == "audit":
        bits = ["%s %s %s" % (e.get("tenavu.audit.action", ""), e.get("tenavu.audit.resource.type", ""), e.get("tenavu.outcome", ""))]
    return point, " ".join(b for b in bits if b.strip()), e.get("body", "")


def main(argv):
    as_json = "--json" in argv
    logs_dir = None
    if "--logs" in argv:
        if argv.index("--logs") + 1 >= len(argv):
            sys.exit("usage: follow.sh <correlation-id | business-key> [--json] [--logs <dir>]")
        logs_dir = argv[argv.index("--logs") + 1]
        argv = [a for a in argv if a != logs_dir]
    args = [a for a in argv if not a.startswith("--")]
    if len(args) != 1:
        sys.exit("usage: follow.sh <correlation-id | business-key> [--json] [--logs <dir>]")
    wanted = args[0]
    found = []
    for service in SERVICES:
        for e in events(lines_of(service, logs_dir)):
            if wanted in (e.get("tenavu.correlation_id"), e.get("tenavu.business.key")):
                found.append((e.get("timestamp", ""), service, e))
    found.sort(key=lambda t: t[0])
    if not found:
        sys.exit("no event carries %r" % wanted)
    for ts, service, e in found:
        if as_json:
            print(json.dumps(e, sort_keys=False))
            continue
        point, detail, body = label(e)
        print("%s  %-3s  %-14s %-34s %s" % (ts[11:23], LAYER[service], point, body[:34], detail))


main(sys.argv[1:])

#!/usr/bin/env python3
"""Reads CloudHub 2.0 with the Connected App of the Maven credential (BRUNOSOUZAS_TRIAL_ANYPOINT_PASSWORD,
`<client id>~?~<secret>`, given by `with-secrets trial --`). Prints no credential and no token.
  cloudhub.py org                    the organisation, its environments and vCores
  cloudhub.py org-id                 the organisation's id, alone
  cloudhub.py url <app>              the public URL of a deployment, alone
  cloudhub.py apps                   the deployments of the environment, with status and public URL
  cloudhub.py logs <app> <file>      the application's log, oldest first, into <file>
"""
import json
import os
import sys
import urllib.parse
import urllib.request

HOST = "https://anypoint.mulesoft.com"
ENVIRONMENT = os.environ.get("CLOUDHUB_ENVIRONMENT", "Sandbox")


def call(path, token=None, body=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    data = json.dumps(body).encode() if body else None
    with urllib.request.urlopen(urllib.request.Request(HOST + path, data, headers), timeout=60) as response:
        return json.load(response)


def login():
    client_id, secret = os.environ["BRUNOSOUZAS_TRIAL_ANYPOINT_PASSWORD"].split("~?~", 1)
    token = call("/accounts/api/v2/oauth2/token", body={
        "grant_type": "client_credentials", "client_id": client_id, "client_secret": secret})["access_token"]
    me = call("/accounts/api/me", token)
    user = me.get("user") or me.get("client") or {}
    org = user.get("organizationId") or user.get("org_id")
    return token, org


def environment(token, org):
    envs = call("/accounts/api/organizations/%s/environments" % org, token)["data"]
    return envs, next(e["id"] for e in envs if e["name"] == ENVIRONMENT)


def deployments(token, org, env):
    return "/amc/application-manager/api/v2/organizations/%s/environments/%s/deployments" % (org, env)


def main(command, *args):
    token, org = login()
    if command == "org-id":
        print(org)
        return
    envs, env = environment(token, org)
    if command == "org":
        info = call("/accounts/api/organizations/%s" % org, token)
        ent = info.get("entitlements", {})
        print("organisation", org, "| environments", [e["name"] for e in envs])
        print({k: ent.get(k) for k in ("vCoresProduction", "vCoresSandbox", "runtimeFabric")},
              "| expires", (info.get("subscription") or {}).get("expiration"))
        return
    base = deployments(token, org, env)
    items = call(base, token).get("items", [])
    if command == "url":
        item = next(i for i in items if i["name"] == args[0])
        full = call("%s/%s" % (base, item["id"]), token)
        print(full["target"]["deploymentSettings"]["http"]["inbound"]["publicUrl"])
        return
    if command == "apps":
        for item in items:
            full = call("%s/%s" % (base, item["id"]), token)
            inbound = full.get("target", {}).get("deploymentSettings", {}).get("http", {}).get("inbound", {})
            print(item["name"], item.get("application", {}).get("status"), item.get("status"),
                  inbound.get("publicUrl", ""))
        return
    name, path = args
    item = next(i for i in items if i["name"] == name)
    full = call("%s/%s" % (base, item["id"]), token)
    spec = full["desiredVersion"]
    lines, page = {}, 0
    while True:
        query = urllib.parse.urlencode({"length": 200, "offset": page * 200, "descending": "false"})
        batch = call("%s/%s/specs/%s/logs?%s" % (base, item["id"], spec, query), token)
        batch = batch.get("data", batch) if isinstance(batch, dict) else batch
        new = {(e.get("timestamp"), e.get("logger"), e.get("message")): e for e in batch}
        if not set(new) - set(lines):
            break
        lines.update(new)
        page += 1
    with open(path, "w") as out:
        for e in sorted(lines.values(), key=lambda e: e.get("timestamp", 0)):
            out.write("%-5s %s %s: %s\n" % (e.get("logLevel", ""), e.get("timestamp"),
                                           e.get("logger", ""), e.get("message", "")))
    print(len(lines), "lines in", path)


if __name__ == "__main__":
    main(*sys.argv[1:])

# Three layers: experience, process and system API, with a queue

`orders-exp-api` (experience, APIkit) calls `orders-prc-api` (process), which calls `orders-sys-api`
(system) and publishes to an ActiveMQ queue that the process API itself consumes. All three use
`tenavu-logger` and `tenavu-errors`, and the process and system APIs write `tenavu-audit` events, on Mule CE, from the `1.0.0-SNAPSHOT`
the three repositories publish to the Central Portal snapshots. The point: **one correlation id
across the three applications' logs**, and **an error of the system API shown at the experience API**
through the process API, each layer logging one `error` event for the failure it handled.

All data is fictitious. The "card processor" is a mock inside the system API, on loopback.

| Application | Host port | Role |
|---|---|---|
| `orders-exp-api` | 8091 | `/api/*`, APIkit router over `orders-exp-api.raml` |
| `orders-prc-api` | 8092 | orders, summary (scatter-gather), sync, cancel, queue consumer |
| `orders-sys-api` | 8093 | payments, records, shipments, sync; the mock backend |
| `broker` | 8161 (console) | ActiveMQ classic, queue `orders.fulfilment` |

## Run it

```sh
sh layers/scripts/build.sh                 # Java 17, Maven 3.9; the first build downloads a lot
cd layers && docker compose up --build -d  # waits for the broker, then the three applications
sh scripts/scenarios.sh                    # all scenarios, saved in layers/out/<scenario>/
sh scripts/scenarios.sh 03-not-found       # or some of them
sh scripts/follow.sh <correlation-id>      # the trail of one id across the three logs
sh scripts/logs.sh sys -f                  # the events of one application
sh scripts/save-logs.sh                    # logs/<service>.log, one file per application
sh scripts/fetch-contract.sh && uv run --with jsonschema python scripts/check.py
docker compose down
```

The same requests are in the Bruno collection, `bruno/layers` (environment `layers`).

## What `check.py` checks

For each scenario: the status the client gets, the problem's `code` where the scenario sets one (04,
09), how many `error` events each layer wrote, every event
valid against `log-event.schema.json` and every error body against `problem.schema.json` (the
contract commit in `contract.ref`), and no planted secret (key, card number, e-mail) in a response or
an event, and no stack trace or internal text in a response. The backends plant them on purpose.

## Scenarios

| # | Scenario | Client gets | `error` events |
|---|---|---|---|
| 01 | success, with a queue message | 201 | none |
| 02, 02b | invalid body, unknown route (APIkit) | 400, 404 | exp |
| 03 | 404 from the backend passed up | 404 | sys, prc, exp |
| 04 | backend 401 → 500 (audit `denied`) | 502, `code: UPSTREAM_AUTH` | sys, prc, exp |
| 04b | backend 422 passed up | 422 | sys, prc, exp |
| 05 | backend timeout | 504 | sys, prc, exp |
| 06a | scatter-gather, three equal 404s | 404 with `causes` | 3 sys, prc, exp |
| 06b | scatter-gather, 404 + 500 + success | 502 | 2 sys, prc, exp |
| 07 | composite 200 with partial failure | 200, `outcome: partial` | sys (hand-built, gap 1) |
| 08 | the queue consumer fails | 201 (already answered) | sys, prc (consumer) |
| 09 | the flow's own error handler | 409, `code: ORD-409` | prc, exp |

## Lab: one case per Mule construct

`sh scripts/lab.sh` calls each case through `POST /lab/<case>` (experience), which the process API runs
(`orders-prc-api/src/main/mule/lab.xml`): `levels`, `foreach`, `parallel-foreach` (502 on purpose),
`object-store`, `choice-async`, `retry`, `vm`; a scheduler writes a heartbeat. `check.py` does not
check them: they are there to read the logs. For payloads and headers, start with `tenavu.log.level`
DEBUG, `tenavu.payload.enabled`, `tenavu.log.headers` and a debug session (`APP_TENAVU_DEBUG_CLIENT__IDS`
and `APP_TENAVU_DEBUG_UNTIL`; `__` is an underscore). Not covered here: database, file, SFTP and SOAP
(`payments-app` has them, except SFTP), and batch and cache, which are enterprise only.

## CloudHub

You need what the root [README](../README.md#run-it-on-cloudhub-20-enterprise-runtime) lists for
CloudHub: a Connected App allowed to publish to Exchange and to deploy, and a Maven settings file
outside this repository with the server `anypoint-exchange-v3`. The Connected App also needs to read
applications in that environment.

```bash
ANYPOINT_CLIENT_ID_AND_SECRET='<client id>~?~<secret>' MAVEN_SETTINGS=<your settings file> sh scripts/deploy-cloudhub.sh
```

The script publishes the three applications to your Exchange and deploys each with one replica of 0.1
vCore. `scripts/cloudhub.py logs <app> <file>` downloads a log.

**The three URLs have no authentication, and the applications log at DEBUG with payloads until you
delete them.** Send fictitious data only. When you are done, delete the three applications in Runtime
Manager; the assets stay in your Exchange until you delete them there.

Run on 2026-12-10 (Mule 4.9.17): the 12
scenarios and the lab cases answered as on CE. Two differences: CloudHub's ingress answers 411 to a
`POST` with neither a body nor a `Content-Length`, before the application; and no event had `trace_id`,
also with a `traceparent` on the request.

## Gaps found (reported, not worked around)

1. A 200 with a partial failure (07) has no official way to write its `error` event: the example builds
   the `problem` by hand in `tenavu-logger:log-json`.
2. A message that fails in the consumer (08) is acknowledged and not redelivered; no event says that it
   was lost. Choosing redelivery or a DLQ is the application's, and the connectors have no seam for it.
3. The connectors pin different commits of `tenavu-contract` (logger `0d22119`, errors `2ae9a64`,
   audit `0b762c0`); the events here were validated against `2ae9a64`.
4. APIkit needs `mulesoft-public` (`repository.mulesoft.org`, releases only) for one transitive library.
5. The `card processor` mock's late answer after a timeout (05) is written by the runtime itself
   (`MULE:SOURCE_RESPONSE_SEND`), outside any handler.
6. The first run showed the automatic end of a failed flow without `http.response.status_code`, as
   `technical` also for a 400 or a 404. Fixed in `tenavu-logger` (tenavu/tenavu-logger#44): a second run
   with that snapshot, the same day, wrote the status on all 34 failed ends, 400, 404, 409 and 422 as
   `business`.

## Not done yet

Of ADR-009: the variants of scenarios 1, 5 and 6 (manual and automatic events, logger without errors,
errors without logger); CI only builds the three applications, it does not run them, so `check.py` is run
by hand; `check.py` reads the events, not the whole log, for planted secrets.

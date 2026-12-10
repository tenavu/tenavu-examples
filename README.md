# tenavu-examples

Mule 4 applications that try the [tenavu](https://github.com/tenavu) connectors end to end. Today
there is one, [`payments-app`](payments-app), which exercises
[`tenavu-logger`](https://github.com/tenavu/tenavu-logger) with card payments and bank transfers.
It calls, each inside `log-request`, an HTTP card processor, an H2 database, an ActiveMQ queue, a
SOAP bank and a folder of files, all inside the application, so that each connector's own fields
show in the events.

A second example, [`layers`](layers/README.md), puts `tenavu-logger`, `tenavu-errors` and
`tenavu-audit` together in three applications (experience, process and system API, with a queue) to
follow one correlation id and one error across them.

**All data is fictitious.** `4111111111111111` is a published test card number.

**Nothing here needs a Mule Enterprise licence.** The application builds from public repositories
and runs on Mule CE; the same application also runs on the Enterprise runtime
([CloudHub 2.0](#run-it-on-cloudhub-20-enterprise-runtime)).

What the connectors cost per request, against Mule's `<logger>` and default error handler, is
measured in [`bench`](bench/README.md).

## What you need

| For | Needed |
|---|---|
| Building | JDK 17, Maven 3.9 (3.10 does not work with the Mule plugins), Git. `mise install` gets the pinned ones |
| Running with Docker | Docker, plus the build above: the image copies the application you built |
| Calling it | [Bruno](https://www.usebruno.com) (the app, or `bru` on the command line), or any HTTP client |

## Build

The connector has no release yet: Maven downloads its SNAPSHOT from the Central Portal.

```bash
mvn -f payments-app/pom.xml clean verify
```

To build against the commit in `connector.ref` instead, as CI does, run
`sh scripts/install-connector.sh` first.

The command runs the MUnit tests on Mule CE and writes
`payments-app/target/payments-app-1.0.0-SNAPSHOT-mule-application.jar`. Run `mvn` from the
repository's root: `.mvn/maven.config` makes Maven ignore your own settings and use a local
repository of its own (`.build/m2`), so nothing private or already cached on your machine is used.
The first build downloads everything and takes a while.

## Run it with Docker (Mule CE)

```bash
docker compose up --build
```

Wait for `Mule is up and kicking`; the application answers on `http://localhost:8091`
(`PAYMENTS_PORT=9000 docker compose up` changes the port). The image downloads Mule CE 4.9.0 (about
175 MB) from MuleSoft's public repository and checks its SHA-256.

On Apple Silicon and other ARM machines the container runs emulated as x86-64, because the CE 4.9.0
distribution has no native launcher for Linux on ARM: it starts more slowly.

Settings, as environment variables of `docker compose up`:

| Variable | Default | What |
|---|---|---|
| `TENAVU_ENVIRONMENT_NAME` | `local` | `deployment.environment.name` of every event |
| `TENAVU_POLICY_MODE` | `default` | `strict` redacts everything the policy does not `allow` |
| `TENAVU_PAYLOAD_ENABLED` | `false` | lets DEBUG events carry `tenavu.payload` |
| `TENAVU_LOG_LEVEL` | `INFO` | `DEBUG` shows the DEBUG events |
| `TENAVU_HASH_KEY` | a demonstration key | the key of `hash`; never use the demonstration one for real data |
| `TENAVU_TRACE_FLOWS_ENABLED`, `TENAVU_TRACE_CALLS_ENABLED` | `true` (from `app.properties`) | the [automatic events](#automatic-events-the-business-key-and-the-summary) of flows and of calls; `false` turns each off |
| `TENAVU_SUMMARY_ENABLED` | `true` | `false` leaves `tenavu.summary` off the end of each flow |
| `TENAVU_DEBUG_CORRELATION_IDS`, `TENAVU_DEBUG_BUSINESS_KEYS` | none | the requests a [debug session](#debug-one-request) follows |
| `TENAVU_DEBUG_UNTIL` | none | when it ends, a UTC time at most 24 hours ahead; without it the values fail the deployment |

[`docker/start.sh`](docker/start.sh) passes each variable to Mule as a system property (it names
each one: `TENAVU_TRACE_FLOWS_ENABLED` is `tenavu.trace.flows.enabled`), and a system property wins over [`app.properties`](payments-app/src/main/resources/app.properties). That file holds the
settings of the example itself: `tenavu.api.layer=process`, both automatic switches and the summary
on, and the peer name of the database calls (`tenavu.trace.peers.payments-db`). A standalone runtime
takes the same names with `-M-D`.

## Call it

Open the folder [`bruno`](bruno) as a collection in Bruno and choose the environment `local`, or
run all of it from the command line:

```bash
cd bruno && bru run -r --env local
```

Then read the events:

```bash
docker compose logs --no-log-prefix payments | grep -E '\] tenavu\.logger[^ :]*: '
```

Each event is one JSON object after the name of its logger, `tenavu.logger.server: ` or
`tenavu.logger.client.http: ` (a child of `tenavu.logger` for each kind of event, or the
`loggerCategory` the application gave it: `order.payment`, `card.auth`, `queue.settlement`; see
[Reading an event](#reading-an-event)). The pattern above matches all of them: the older
`'] tenavu.logger: '` finds none.

| Request | Status | What to look for in the events |
|---|---|---|
| `payments/approved` | 201 | `server.start`; the insert (`db.operation.name` `insert`, `tenavu.db.affected_rows` 1); the card call (`server.service.name` `card-processor`, `http.response.status_code` 200) and, between its two events, `server.start` and `server.end` of `card-processor-mock-flow`, which the application does not log (automatic); `internal`; the update, as an automatic pair with no event name or stage, `db.operation.name` `update` and no row count; `producer.send` with `messaging.system.name` `jms`; `server.end` with `tenavu.summary`. Method, route and `tenavu.client.id` (the `client_id` header) on the start; status 201, duration and outcome `success` on the end; the order id as `tenavu.business.key` and `tenavu.api.layer` `process` on every event, the processor's included; card `************1111`; no CVV and no `Authorization`; holder, e-mail, phone and postcode `[REDACTED]`; `customerReference` as `hmac:…`; never the SQL statement |
| `payments/declined` | 402 | `client.end` of the card call with `error.type` `HTTP:FORBIDDEN` and `http.response.status_code` 403, `error` with the same type; `server.end` with status 402, outcome `declined`, `tenavu.outcome_category` `business`, and a summary whose `error` is `HTTP:FORBIDDEN` and whose last call has status 403. The processor's own automatic `server.end` reads its 403 as `failure` and `technical`: it is the processor's view of its answer, not the payment's |
| `payments/processor-error` | 502 | `error.type` `HTTP:INTERNAL_SERVER_ERROR` and status 500 on the card call; `server.end` with status 502 and outcome `failure`, computed by the connector from the status, and `tenavu.outcome_category` `technical` |
| `payments/processor-timeout` | 504 | `error.type` `HTTP:TIMEOUT`, no status (no response came) and `tenavu.duration_ms` about 2000 on `client.end`; `server.end` 504, `failure`, `technical`. The processor's own `server.end` comes after the payment's (2.7 seconds later in a run), when its 5 seconds end. The runtime also logs its own HTTP error and a `Broken pipe` warning |
| `payments/duplicate` | 409 | the last order id again: the insert is refused before the card is called (any order id seen before is refused, also one declined or failed), `client.end` with `error.type` `DB:QUERY_EXECUTION`, `db.response.status_code` `23505` (the SQLSTATE) and `tenavu.db.vendor_code`; no `exception.message` on `error`, which would repeat the row; `server.end` 409, `rejected`, `business`; the summary's only call is the insert, with the SQLSTATE and no status |
| `settlements/settle` | 200 or 204 | takes the oldest approved payment off the queue: `client.end` of `jms:consume` with `messaging.destination.name`, `messaging.message.id`, `tenavu.messaging.redelivered` and `tenavu.messaging.delivery_count`. 204 when the queue is empty: `error.type` `JMS:TIMEOUT` and nothing of a message |
| `transfers/bank-transfer` | 202 | sort code, account number, NINO and IBAN `[REDACTED]`, also inside the free text; the SOAP call with `rpc.system.name` `soap` and the transport's status 200; the transfer id as `tenavu.business.key` on the start, the call and the end. The bank's own start and end (automatic) have no key: nothing sends it over SOAP |
| `transfers/rejected-transfer` | 422 | a SOAP fault: `error.type` `WSC:SOAP_FAULT` and `rpc.status_code` `Client`; never the fault's reason or detail, which name the account; no `exception.message` on `error` |
| `transfers/reconciliation-csv` | 202 | `tenavu.content` is `[REDACTED]`: CSV is not read. The file is kept with `file:write`, whose `client.end` reads nothing after the call |
| `transfers/reconciliation-latest` | 200 | `file:read` of that file: `file.size`, never its path or name. 404 when no file was kept yet |
| `other/large-body` | 202 | `tenavu.truncated` `true`, no content: an event is at most 7168 bytes |
| `other/secrets` | 202 | `password`, `client_secret` and `api_key` removed |
| `other/what-can-pass` | 202 | **values that do appear**, two of the documented limits: a card number glued to other digits, a field named `newPassword`. The third, `client_secret=…` held as text inside a string, no longer does: the floor now replaces the name and its value with `[REDACTED]` |

**Read the last one before relying on masking.** It is a best-effort control over known formats and
field names; the connector's
[README](https://github.com/tenavu/tenavu-logger#what-the-floor-does-not-cover) lists what it does
not cover.

A payment without an order id is answered 400 before anything is kept. A payment body that is not
valid JSON is answered 400. Its error handler gives the `error` events
`error="#[null]"`: the connector would write the error's description as `exception.message`, and that
description quotes the request (in a run, the holder name came through, while the card number was
masked). The events keep their trace point, `tenavu.process.stage` and message, and have no `error.type`.

The data policy of the application is
[`tenavu/policy.yaml`](payments-app/src/main/resources/tenavu/policy.yaml): it turns on the `uk`
pack, names two extra fields and lists what stays readable in `strict` mode.

## Trace points

The flows write the connector's trace points and the message; the connector fills the rest from the
Mule event.

| Flow | Events |
|---|---|
| `payments-flow` (HTTP) | `server.start` (with the business key); `client.start` and `client.end` around the insert of the pending payment (`peer="payments-db"`) and around the processor call (`peer="card-processor"`); `internal` once the card is authorised; the pair of the update, written by the connector itself (no `log-request`); `producer.send` for the publish to the settlement queue (`peer="settlement"`); `server.end`. An error handler writes `error` and `server.end` |
| `card-processor-mock-flow`, `bank-mock-flow` (HTTP, the simulated partners) | nothing written by the flow: with `tenavu.trace.flows.enabled` the connector writes `server.start` and `server.end` (`Flow started`, `Flow finished`), and the processor's carry the business key it was sent |
| `settlements-flow` (HTTP) | `server.start`, the pair around `jms:consume`, `server.end` with `app.order.id` of the settled payment |
| `transfers-flow` (HTTP) | `server.start` (with the transfer id as business key), the pair around `wsc:consume` of the bank (`peer="bank"`), `server.end`; a fault adds `error` |
| `reconciliations-flow`, `latest-reconciliation-flow` (HTTP) | `server.start`, the pair around `file:write` or `file:read` (`peer="reconciliations"`), `server.end` |
| `notes-flow` | `server.start` (INFO, with the content), a second `server.start` at DEBUG that carries the payload, `server.end` |

- The flows set `vars.httpStatus` wherever they choose the HTTP status, and the connector reads it on
  `server.end` (`http.response.status_code`); with the status it computes `tenavu.outcome`, except for
  `declined` and `rejected`, which the application gives.
- Nothing is passed by hand that the connector fills: method, route, client id, status, duration,
  outcome, error type and message, the location of the call and `tenavu.connector`. The logger leaves
  out, with a warning, an attribute it fills itself.
- `log-request` fills the fields of the connector it wraps by itself, from the call's own result or
  error ([fields per connector](https://github.com/tenavu/tenavu-logger#fields-per-connector)). The
  insert, the update, the card call and the SOAP call keep their result in a variable (`target`) and
  still get their own fields: an operation with a `target` leaves the message as it was, and the
  connector does not take the previous call's attributes or row count for this one's. Never written: a statement or its values, a database
  error's message, a fault's reason or detail, a message's user properties, a file's path or name.
- The broker (ActiveMQ, `vm://` inside the application, nothing kept on disk) and the database (H2
  in memory) are libraries the runtime shares with the connectors (`sharedLibraries` of the
  `mule-maven-plugin`). The bank and the card processor are flows of the application on a second
  port. A restart empties the queue and the table.
- `tenavu.process.stage` is set on the events of the payments flow. The flow passes `processStage`
  as `audit-logging-lib` users know it (`PAYMENT_RECEIVED`, `PAYMENT_PENDING`, `CARD_AUTHORISATION`,
  `CARD_AUTHORISED`, `PAYMENT_APPROVED`, `SETTLEMENT_QUEUED`, `PAYMENT_COMPLETED`, `PAYMENT_DECLINED`,
  `PAYMENT_FAILED`, `PAYMENT_REJECTED`), and the connector
  writes it in lowercase snake_case (`payment_received`, `card_authorisation`, ...)
  ([contract](https://github.com/tenavu/tenavu-contract/blob/main/docs/contract.md), section 1
  "Process stage" and section 4).
- The flows still write what they chose to write, and the connector writes only what no flow wrote
  (it never writes a second start, end or call event for the same thing). So here the automatic
  events are the two simulated partners' flows and the database update; every other flow and call
  is written by hand, with an event name and a stage.
- No flow here is started by a file, scheduler or queue (the settlement queue is read by
  `jms:consume` inside an HTTP flow); one that is writes `consumer.start` and `consumer.end` instead
  of `server.start` and `server.end`.

## Automatic events, the business key and the summary

All of this is set with properties and a few lines of the flows; nothing here is code of the
connector's.

- **API layer.** `tenavu.api.layer=process` in `app.properties`: every event carries it. A value
  other than `experience`, `process` or `system` fails the deployment.
- **The global element.** `Tenavu_Logger_Config` in `global.xml` holds the environment, the version,
  the layer and the payload and summary switches of every event, each read from its property. The
  other settings (automatic events, debug session, policy) stay properties.
- **Business key.** `payments-flow` gives the order id, and `transfers-flow` the transfer id, once, on
  `server.start` (`businessKey=`). From there every event of the request holds `tenavu.business.key`,
  also those of the calls, of the error handlers and of the automatic events. The payment keeps its
  start event in a variable (`log-json` with a `target`) and sends the key on to the card
  processor with `TenavuLogger::businessHeaders(...)` in the request headers; the processor's flow,
  in the same application, adopts it on its own `server.start`. A request without an order id has no
  key.
  **The key is dropped, not masked, when the data rules would change it.** In a first run, two of
  six order ids made of `ORDER-` and 13 digits (the time in milliseconds) looked like a card number to
  the connector's detector (a number of 13 to 19 digits that passes the check digit), and those
  payments had no key at all. Bruno's requests now use letters and digits, and your own keys should
  never be personal data or a long number.
- **Automatic events.** `tenavu.trace.flows.enabled` and `tenavu.trace.calls.enabled` are on in
  `app.properties`. The deployment writes `tenavu-logger: automatic events are on for flows and the
  calls of ...` (a `com.tenavu.logger` line); without it, nothing automatic is written. The events
  have no event name, stage or attributes, and `tenavu.trace.peers.payments-db` gives the database
  calls their `server.service.name`. A call that has a `target` (the update has) is written with
  what is known before the call, so it has no row count.
- **Execution summary.** Each `server.end` has `tenavu.summary`: the stages the request went through,
  each call in the order it finished (`tenavu.connector`, `server.service.name`, duration, status or
  `error.type`, and where it is in the XML) and, when the flow failed, the error and its location.
  Never a message. `tenavu.summary.enabled=false` turns it off.
- **Outcome category.** On a `server.end` that is not `success`, `tenavu.outcome_category` says
  `business` (declined, rejected, a 4xx the caller caused) or `technical`: the connector computes it.

### Debug one request

A debug session writes, for each event of the requests it follows, one more line at `DEBUG` on
`tenavu.logger.debug` with `tenavu.debug_session` `true` (the request's headers listed in
`tenavu.log.headers`, the query, and with `TENAVU_PAYLOAD_ENABLED=true` the payload), while every other
request stays at `INFO`. The time it ends is at most 24 hours ahead, so it is never written in a file
of the repository: it comes from the environment. With macOS or Linux:

```bash
TENAVU_DEBUG_CORRELATION_IDS=debug-session-demo \
TENAVU_DEBUG_UNTIL=$(date -u -v+2H +%Y-%m-%dT%H:%M:%SZ) \
docker compose up --build
```

(on Linux, `date -u -d '+2 hours' +%Y-%m-%dT%H:%M:%SZ`). The log then says `a debug session is on for 1
value until ...`. The Bruno request `payments/approved-debug-session` sends the header
`x-correlation-id: debug-session-demo`, which the runtime uses as the correlation id; it got three
extra lines (the payment's `server.start`, the processor's `server.start` and the card call's
`client.end`: only an event that gains a field at `DEBUG` gets a line), and the 13 requests of the
other scenarios none. The application's [`log4j2.xml`](payments-app/src/main/resources/log4j2.xml)
sets `tenavu.logger.debug` to `DEBUG`: the level of `tenavu.logger` does not reach it, and without
it a session warns at deployment and writes nothing. A caller chooses the correlation id, so keep
the list short and the end near.

## Reading an event

Every event is one line of JSON, so that a program reads it as it is and a person can paste it into
any editor that indents JSON (or pipe the log through `jq`). The `server.end` of `payments/approved`:

```
tenavu.logger.order.payment: {"timestamp":"2026-12-06T21:44:18.592Z","severity_text":"INFO","severity_number":9,"body":"Payment approved","service.name":"payments-app","service.version":"1.0.0-SNAPSHOT","deployment.environment.name":"local","tenavu.contract.version":"1.0","tenavu.correlation_id":"305fa1d0-f1be-11f1-b33c-4e6b732ada24","tenavu.api.layer":"process","tenavu.business.key":"ORDER-MXCDCWH3","tenavu.flow.name":"payments-flow","otel.event.name":"payments.payment_finished","tenavu.trace_point":"server.end","tenavu.process.stage":"payment_completed","http.response.status_code":201,"tenavu.duration_ms":281,"tenavu.media_type":"application/json","app.order.id":"ORDER-MXCDCWH3","tenavu.summary":{"stages":["payment_received","payment_pending","card_authorisation","card_authorised","settlement_queued"],"calls":[{"tenavu.connector":"db","server.service.name":"payments-db","tenavu.component.path":"payments-flow/processors/5/processors/0","code.file.path":"payments.xml","code.line.number":59,"tenavu.duration_ms":48},{"tenavu.connector":"http","server.service.name":"card-processor","http.response.status_code":200,"tenavu.component.path":"payments-flow/processors/6/processors/0","code.file.path":"payments.xml","code.line.number":68,"tenavu.duration_ms":81},{"tenavu.connector":"db","server.service.name":"payments-db","tenavu.component.path":"payments-flow/processors/8","code.file.path":"payments.xml","code.line.number":81,"tenavu.duration_ms":9},{"tenavu.connector":"jms","server.service.name":"settlement","tenavu.component.path":"payments-flow/processors/9/processors/0","code.file.path":"payments.xml","code.line.number":87,"tenavu.duration_ms":19}]},"tenavu.outcome":"success"}
```

The application gave the message, the event name, the trace point, the process stage (passed as
`PAYMENT_COMPLETED`, written normalised), `app.order.id` and, on `server.start`, the business key; the
connector filled the rest, including the status, the duration since `server.start`, the outcome, the
API layer from the property and `tenavu.summary`. In the summary the first call (the insert) and the
third (the update) are the database; the last is the publish.

The line begins with the logger, here `tenavu.logger.order.payment` (the operation's
`loggerCategory`; without one, the kind of event, as in `tenavu.logger.server`); with the pattern of the example's
`log4j2.xml` the log line is `INFO  <date> [<thread>] tenavu.logger.order.payment: {...}`.

## Run it on your own Mule CE

Without Docker, on **Linux x86-64**. The CE 4.9.0 distribution has no launcher for current macOS or
for Linux on ARM, so use Docker there. Windows has `bin\mule.bat`; it is not tested here.

1. Download the runtime from MuleSoft's public repository and check it:

   ```bash
   curl -fLO https://repository.mulesoft.org/releases/org/mule/distributions/mule-standalone/4.9.0/mule-standalone-4.9.0.tar.gz
   ```

   ```bash
   echo "f66a8fac33918a2ba9c23993e8cc467eeddab80b79029fa0039d0a17851f97a8  mule-standalone-4.9.0.tar.gz" | sha256sum -c -
   ```

2. Unpack it and point `JAVA_HOME` at a JDK or JRE 17:

   ```bash
   tar -xzf mule-standalone-4.9.0.tar.gz
   ```

3. Copy the application into it:

   ```bash
   cp payments-app/target/payments-app-1.0.0-SNAPSHOT-mule-application.jar mule-standalone-4.9.0/apps/payments-app.jar
   ```

4. Start it in the foreground. Settings are system properties:

   ```bash
   mule-standalone-4.9.0/bin/mule -M-Dtenavu.environment.name=local
   ```

The events are on the console and in `logs/`. If the last lines are slow to appear on the console,
add `wrapper.console.flush=TRUE` to `conf/wrapper.conf`. The application listens on port 8081
(`-M-Dhttp.port=…` changes it); its simulated card processor and bank listen on 127.0.0.1:8082
(`-M-Dprocessor.port=…`). Reconciliation files are kept in `/tmp/reconciliations`
(`-M-Dreconciliations.dir=…` changes the folder under which `reconciliations/` is made).

## Use the connector in your application (CE or Enterprise)

The connector declares the product `MULE`, so it deploys on both runtimes. Until its first release,
add the Central Portal's snapshot repository:

```xml
<repository>
  <id>central-snapshots</id>
  <url>https://central.sonatype.com/repository/maven-snapshots/</url>
  <releases><enabled>false</enabled></releases>
  <snapshots><enabled>true</enabled></snapshots>
</repository>
```

and the dependency:

```xml
<dependency>
  <groupId>com.tenavu</groupId>
  <artifactId>tenavu-logger-connector</artifactId>
  <version>1.0.0-SNAPSHOT</version>
  <classifier>mule-plugin</classifier>
</dependency>
```

and give the environment, without which no event is written: the property `tenavu.environment.name`,
or the global element of the connector, which this example uses
([`global.xml`](payments-app/src/main/mule/global.xml)):

```xml
<tenavu-logger:config name="Tenavu_Logger_Config" environmentName="${tenavu.environment.name}"/>
```

The element also takes `serviceVersion`, `apiLayer`, `payloadEnabled` and `summaryEnabled`; the
example sets those too, each from its property in `app.properties`, so a variable of `docker/start.sh`
still wins. The element is optional: the properties alone do the same. On the
Enterprise runtime there is nothing else to change:

- Keep your own settings and repositories; this repository's `.mvn/` is only for its own build.
- In Anypoint Studio or Code Builder, add the dependency to the project's `pom.xml`; it is found
  in your local Maven repository after the install above.
- Give `tenavu.policy.hash_key` as a secure or protected property, never in a file.
- In the `log4j2.xml`, give `tenavu.logger` and its children (`tenavu.logger.server`,
  `tenavu.logger.client.http`, ...) a level and nothing else: no appender of their own and no
  `additivity="false"`, so that the events go to the root logger's appender. With an appender of its
  own, on CloudHub 2.0 (Mule 4.9.17) the events were lost without any error. To follow a
  [debug session](#debug-one-request) also set `<AsyncLogger name="tenavu.logger.debug" level="DEBUG"/>`.
  See the [`log4j2.xml`](payments-app/src/main/resources/log4j2.xml) of the example.
- The properties of the connector (`tenavu.api.layer`, the automatic switches, the summary) go in
  the application's properties; Docker's environment variables above exist only in this repository's
  image.

## Run it on CloudHub 2.0 (Enterprise runtime)

You need an Anypoint organisation, a Connected App allowed to publish to Exchange and to deploy,
and a Maven settings file **outside this repository** with its credential:

```xml
<settings>
  <servers>
    <server>
      <id>anypoint-exchange-v3</id>
      <username>~~~Client~~~</username>
      <password>${env.ANYPOINT_CLIENT_ID_AND_SECRET}</password>
    </server>
  </servers>
</settings>
```

`ANYPOINT_CLIENT_ID_AND_SECRET` is `<client id>~?~<client secret>`. Then:

```bash
ANYPOINT_ORG_ID=<business group id> MAVEN_SETTINGS=<your settings file> CLOUDHUB_ENVIRONMENT=<environment> sh scripts/deploy-cloudhub.sh
```

The script publishes the application to your Exchange (as `payments-app`, `1.0.0-SNAPSHOT`) and
deploys it as `tenavu-payments-example` with one replica of 0.1 vCore. Only the API is
public: the simulated card processor listens on the loopback address. Running the script again publishes the
same `-SNAPSHOT` again and redeploys. Without `TENAVU_HASH_KEY` each deployment gets a random key, so
the `hmac:` values change between deployments. In Bruno, put the public URL
that Runtime Manager shows into the environment `cloudhub`. The events are in the application's logs
in Runtime Manager.

**What is known about this application on CloudHub 2.0.** Only what the connector's
[README](https://github.com/tenavu/tenavu-logger#verified-runtimes) records of its run of
2026-12-03 and 2026-12-04, with connector `673314f` and the trace point names of that day: the event
as one JSON line, the scope with this example (21 events of its requests, valid against the event
schema), and that a `tenavu.logger` with an appender of its own and `additivity="false"` lost every
event while the root logger's appender kept them all. **Not run there in this change:** the
current connector (`8a8d57b`), the categories under `tenavu.logger` (the connector's README lists
a level set for a category on CloudHub 2.0 as not verified), the automatic events (a spike ran
their registration there, not this code), the summary, the business key, and a debug session
(including a level set for `tenavu.logger.debug` in Runtime Manager). The configuration of this
example follows the connector's advice for CloudHub (levels only), but it was run on Mule CE 4.9.0
in Docker, not there.

**The public URL has no authentication.** Send test data only, and when you are done delete the
application in Runtime Manager (Applications, the application, Delete). The asset stays in your
Exchange until you delete it there.

## What was checked

| Where | How | Date |
|---|---|---|
| Mule CE 4.9.0, Java 17, connector `f893d37` (fields per connector: HTTP, DB on H2, JMS on ActiveMQ, SOAP, File) | MUnit (17 tests), and the collection against the Docker image: 63 events, all valid against the contract's event schema; no statement, fault reason or detail, file path or name in any of them | 2026-12-05 |
| Mule CE 4.9.0, Java 17, connector `9ea65e9` (one JSON line, the stage normalised) | MUnit (10 tests), and the collection against the Docker image: 30 events, all valid against the contract's event schema, the message of each line one JSON object and nothing after it | 2026-12-05 |
| Mule CE 4.9.0, Java 17, connector `673314f` | MUnit (10 tests), and the collection against the Docker image: 30 events | 2026-12-04 |
| Mule CE 4.9.0, Java 17, connector `8a8d57b` (`main`, the squash of that branch, with the same files as `cd595ae`) | MUnit (17 tests), and the collection against the Docker image: 87 events, each line valid JSON; not checked against the contract's event schema, the debug session not repeated | 2026-12-07 |
| Mule CE 4.9.0, Java 17, connector `cd595ae` (the same branch after its review of the global element) | MUnit (17 tests), and the collection against the Docker image: 87 events, each line valid JSON; the card call's `client.start` has neither `http.request.body.size` nor `tenavu.media_type`; not checked against the contract's event schema, the debug session not repeated | 2026-12-07 |
| Mule CE 4.9.0, Java 17, connector `bf1e135` (the same branch, with no payload size or media type on `client.start` of a call that builds its own body) | MUnit (17 tests), and the collection against the Docker image: 87 events, each line valid JSON; the card call's `client.start` has neither `http.request.body.size` nor `tenavu.media_type`; not checked against the contract's event schema, the debug session not repeated | 2026-12-07 |
| Mule CE 4.9.0, Java 17, connector `587823a` (branch `feature/sw-363-implement-ergonomics`: `log-json`, the global element `tenavu-logger:config`) | MUnit (17 tests), and the collection against the Docker image: 87 events, each line valid JSON; not checked against the contract's event schema, the debug session not repeated | 2026-12-07 |
| Mule CE 4.9.0, Java 17, connector `b456d98` (API layer, business key, categories, automatic events, summary, debug session, masking floor) | MUnit (17 tests), and the collection against the Docker image: 86 events, each line valid JSON, no line at `DEBUG`. With connector `d9ac8bb` the same, 87 events, and again with `TENAVU_DEBUG_CORRELATION_IDS` and `TENAVU_DEBUG_UNTIL` set: 90 lines, the 3 extra ones of the request that carried the correlation id (not repeated with `b456d98`). The events were not checked against the contract's event schema in these runs | 2026-12-06 |
| CE, `strict` mode with DEBUG payload | the collection against the Docker image, `TENAVU_POLICY_MODE=strict TENAVU_PAYLOAD_ENABLED=true TENAVU_LOG_LEVEL=DEBUG` | 2026-12-04 |
| CloudHub 2.0, Mule 4.9.17 LTS, Java 17, connector `673314f` | the collection: 30 events, all valid against the contract's event schema, masking as in Docker | 2026-12-04 |

Not checked: a company policy from a jar here (the connector's own tests cover it on CE), the hash
key from the Secure Configuration Properties module, other runtimes, more than one replica, and
CloudHub 2.0 with connector `9ea65e9`, `f893d37`, `d9ac8bb`, `b456d98`, `587823a`, `bf1e135`, `cd595ae` or `8a8d57b`, `strict` mode and the DEBUG payload with `8a8d57b`, a debug session with a business key or a client id, an SFTP server, and a broker or database outside
the application.

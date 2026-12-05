# tenavu-examples

Mule 4 applications that try the [tenavu](https://github.com/tenavu) connectors end to end. Today
there is one, [`payments-app`](payments-app), which exercises
[`tenavu-logger`](https://github.com/tenavu/tenavu-logger) with card payments and bank transfers.
It calls, each inside `log-request`, an HTTP card processor, an H2 database, an ActiveMQ queue, a
SOAP bank and a folder of files, all inside the application, so that each connector's own fields
show in the events.

**All data is fictitious.** `4111111111111111` is a published test card number.

**Nothing here needs a Mule Enterprise licence.** The application builds from public repositories
and runs on Mule CE; the same application also runs on the Enterprise runtime
([CloudHub 2.0](#run-it-on-cloudhub-20-enterprise-runtime)).

## What you need

| For | Needed |
|---|---|
| Building | JDK 17, Maven 3.9 (3.10 does not work with the Mule plugins), Git. `mise install` gets the pinned ones |
| Running with Docker | Docker, plus the build above: the image copies the application you built |
| Calling it | [Bruno](https://www.usebruno.com) (the app, or `bru` on the command line), or any HTTP client |

## Build

The connector is not published yet, so build it first, at the commit in `connector.ref`:

```bash
sh scripts/install-connector.sh
```

```bash
mvn -f payments-app/pom.xml clean verify
```

The second command runs the MUnit tests on Mule CE and writes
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

## Call it

Open the folder [`bruno`](bruno) as a collection in Bruno and choose the environment `local`, or
run all of it from the command line:

```bash
cd bruno && bru run -r --env local
```

Then read the events:

```bash
docker compose logs --no-log-prefix payments | grep '] tenavu.logger: '
```

Each event is one JSON object after `tenavu.logger: ` (see [Reading an event](#reading-an-event)).

| Request | Status | What to look for in the events |
|---|---|---|
| `payments/approved` | 201 | `server.start`; the insert (`db.operation.name` `insert`, `tenavu.db.affected_rows` 1); the card call (`server.service.name` `card-processor`, `http.response.status_code` 200); `internal`; the update (`affected_rows` 1); `producer.send` with `messaging.system.name` `jms`; `server.end`; each with its `tenavu.process.stage`. Method, route and `tenavu.client.id` (the `client_id` header) on the start; status 201, duration and outcome `success` on the end; card `************1111`; no CVV and no `Authorization`; holder, e-mail, phone and postcode `[REDACTED]`; `customerReference` as `hmac:…`; never the SQL statement |
| `payments/declined` | 402 | `client.end` of the card call with `error.type` `HTTP:FORBIDDEN` and `http.response.status_code` 403, `error` with the same type; `server.end` with status 402 and outcome `declined` |
| `payments/processor-error` | 502 | `error.type` `HTTP:INTERNAL_SERVER_ERROR` and status 500 on the card call; `server.end` with status 502 and outcome `failure`, computed by the connector from the status |
| `payments/processor-timeout` | 504 | `error.type` `HTTP:TIMEOUT`, no status (no response came) and `tenavu.duration_ms` about 2000 on `client.end`; `server.end` 504, `failure`. The runtime also logs its own HTTP error and a `Broken pipe` warning |
| `payments/duplicate` | 409 | the last order id again: the insert is refused before the card is called (any order id seen before is refused, also one declined or failed), `client.end` with `error.type` `DB:QUERY_EXECUTION`, `db.response.status_code` `23505` (the SQLSTATE) and `tenavu.db.vendor_code`; no `exception.message` on `error`, which would repeat the row; `server.end` 409, `rejected` |
| `settlements/settle` | 200 or 204 | takes the oldest approved payment off the queue: `client.end` of `jms:consume` with `messaging.destination.name`, `messaging.message.id`, `tenavu.messaging.redelivered` and `tenavu.messaging.delivery_count`. 204 when the queue is empty: `error.type` `JMS:TIMEOUT` and nothing of a message |
| `transfers/bank-transfer` | 202 | sort code, account number, NINO and IBAN `[REDACTED]`, also inside the free text; the SOAP call with `rpc.system.name` `soap` and the transport's status 200 |
| `transfers/rejected-transfer` | 422 | a SOAP fault: `error.type` `WSC:SOAP_FAULT` and `rpc.status_code` `Client`; never the fault's reason or detail, which name the account; no `exception.message` on `error` |
| `transfers/reconciliation-csv` | 202 | `tenavu.content` is `[REDACTED]`: CSV is not read. The file is kept with `file:write`, whose `client.end` reads nothing after the call |
| `transfers/reconciliation-latest` | 200 | `file:read` of that file: `file.size`, never its path or name. 404 when no file was kept yet |
| `other/large-body` | 202 | `tenavu.truncated` `true`, no content: an event is at most 7168 bytes |
| `other/secrets` | 202 | `password`, `client_secret` and `api_key` removed |
| `other/what-can-pass` | 202 | **values that do appear**, three of the documented limits: a secret held as text inside a string, a card number glued to other digits, a field named `newPassword` |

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
| `payments-flow` (HTTP) | `server.start`; `client.start` and `client.end` around the insert of the pending payment (`peer="payments-db"`) and around the processor call (`peer="card-processor"`); `internal` once the card is authorised; the pair around the update; `producer.send` for the publish to the settlement queue (`peer="settlement"`); `server.end`. An error handler writes `error` and `server.end` |
| `settlements-flow` (HTTP) | `server.start`, the pair around `jms:consume`, `server.end` with `app.order.id` of the settled payment |
| `transfers-flow` (HTTP) | `server.start`, the pair around `wsc:consume` of the bank (`peer="bank"`), `server.end`; a fault adds `error` |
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
- No flow here is started by a file, scheduler or queue (the settlement queue is read by
  `jms:consume` inside an HTTP flow); one that is writes `consumer.start` and `consumer.end` instead
  of `server.start` and `server.end`.

## Reading an event

Every event is one line of JSON, so that a program reads it as it is and a person can paste it into
any editor that indents JSON (or pipe the log through `jq`). The `server.end` of `payments/approved`:

```
{"timestamp":"2026-12-05T10:10:00.957Z","severity_text":"INFO","severity_number":9,"body":"Payment approved","service.name":"payments-app","service.version":"1.0.0-SNAPSHOT","deployment.environment.name":"local","tenavu.contract.version":"1.0","tenavu.correlation_id":"081ab4b0-f094-11f1-a22a-da8cc88204be","tenavu.flow.name":"payments-flow","otel.event.name":"payments.payment_finished","tenavu.trace_point":"server.end","tenavu.process.stage":"payment_completed","http.response.status_code":201,"tenavu.duration_ms":242,"tenavu.media_type":"application/json","app.order.id":"ORDER-1796465400691","tenavu.outcome":"success"}
```

The application gave the message, the event name, the trace point, the process stage (passed as
`PAYMENT_COMPLETED`, written normalised) and `app.order.id`; the connector filled the rest, including the status, the duration since
`server.start` and the outcome.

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

The connector declares the product `MULE`, so it deploys on both runtimes. Until it is published,
install it into your own Maven repository:

```bash
EXAMPLES_REPO="$HOME/.m2/repository" sh scripts/install-connector.sh
```

Without `EXAMPLES_REPO` the script installs into this repository's `.build/m2`, which only the
example's build reads. Then add:

```xml
<dependency>
  <groupId>com.tenavu</groupId>
  <artifactId>tenavu-logger-connector</artifactId>
  <version>1.0.0-SNAPSHOT</version>
  <classifier>mule-plugin</classifier>
</dependency>
```

and set the property `tenavu.environment.name`, without which the deployment fails. On the
Enterprise runtime there is nothing else to change:

- Keep your own settings and repositories; this repository's `.mvn/` is only for its own build.
- In Anypoint Studio or Code Builder, add the dependency to the project's `pom.xml`; it is found
  in your local Maven repository after the install above.
- Give `tenavu.policy.hash_key` as a secure or protected property, never in a file.
- Do not give `tenavu.logger` its own console appender with `additivity="false"` if the
  application goes to CloudHub 2.0: on Mule 4.9.17 the events were lost without any error. See the
  [`log4j2.xml`](payments-app/src/main/resources/log4j2.xml) of the example.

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

`ANYPOINT_CLIENT_ID_AND_SECRET` is `<client id>~?~<client secret>`. Then, after
`scripts/install-connector.sh`:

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

**The public URL has no authentication.** Send test data only, and when you are done delete the
application in Runtime Manager (Applications, the application, Delete). The asset stays in your
Exchange until you delete it there.

## What was checked

| Where | How | Date |
|---|---|---|
| Mule CE 4.9.0, Java 17, connector `f893d37` (fields per connector: HTTP, DB on H2, JMS on ActiveMQ, SOAP, File) | MUnit (17 tests), and the collection against the Docker image: 63 events, all valid against the contract's event schema; no statement, fault reason or detail, file path or name in any of them | 2026-12-05 |
| Mule CE 4.9.0, Java 17, connector `9ea65e9` (one JSON line, the stage normalised) | MUnit (10 tests), and the collection against the Docker image: 30 events, all valid against the contract's event schema, the message of each line one JSON object and nothing after it | 2026-12-05 |
| Mule CE 4.9.0, Java 17, connector `673314f` | MUnit (10 tests), and the collection against the Docker image: 30 events | 2026-12-04 |
| CE, `strict` mode with DEBUG payload | the collection against the Docker image, `TENAVU_POLICY_MODE=strict TENAVU_PAYLOAD_ENABLED=true TENAVU_LOG_LEVEL=DEBUG` | 2026-12-04 |
| CloudHub 2.0, Mule 4.9.17 LTS, Java 17, connector `673314f` | the collection: 30 events, all valid against the contract's event schema, masking as in Docker | 2026-12-04 |

Not checked: a company policy from a jar here (the connector's own tests cover it on CE), the hash
key from the Secure Configuration Properties module, other runtimes, more than one replica, and
CloudHub 2.0 with connector `9ea65e9` or `f893d37`, an SFTP server, and a broker or database outside
the application.

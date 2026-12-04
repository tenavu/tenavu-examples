# tenavu-examples

Mule 4 applications that try the [tenavu](https://github.com/tenavu) connectors end to end. Today
there is one, [`payments-app`](payments-app), which exercises
[`tenavu-logger`](https://github.com/tenavu/tenavu-logger) with card payments and bank transfers.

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

Each event is one JSON object after `tenavu.logger: `.

| Request | Status | What to look for in the events |
|---|---|---|
| `payments/approved` | 201 | `START`, `BEFORE_REQUEST`, `AFTER_REQUEST`, `END`; card `************1111`; no CVV and no `Authorization`; holder, e-mail, phone and postcode `[REDACTED]`; `customerReference` as `hmac:…` |
| `payments/declined` | 402 | `error.type` `HTTP:FORBIDDEN`, outcome `declined` |
| `payments/processor-error` | 502 | `error.type` `HTTP:INTERNAL_SERVER_ERROR`; a fixed message, not the error's description |
| `payments/processor-timeout` | 504 | `error.type` `HTTP:TIMEOUT`, `tenavu.duration_ms` about 2000. The runtime also logs its own HTTP error and a `Broken pipe` warning |
| `transfers/bank-transfer` | 202 | sort code, account number, NINO and IBAN `[REDACTED]`, also inside the free text |
| `transfers/reconciliation-csv` | 202 | `tenavu.content` is `[REDACTED]`: CSV is not read |
| `other/large-body` | 202 | `tenavu.truncated` `true`, no content: an event is at most 7168 bytes |
| `other/secrets` | 202 | `password`, `client_secret` and `api_key` removed |
| `other/what-can-pass` | 202 | **values that do appear**, three of the documented limits: a secret held as text inside a string, a card number glued to other digits, a field named `newPassword` |

**Read the last one before relying on masking.** It is a best-effort control over known formats and
field names; the connector's
[README](https://github.com/tenavu/tenavu-logger#what-the-floor-does-not-cover) lists what it does
not cover.

A payment body that is not valid JSON is answered 400, and the event holds only a fixed message and
the error type. An error's description can quote the request, so the example never logs it.

The data policy of the application is
[`tenavu/policy.yaml`](payments-app/src/main/resources/tenavu/policy.yaml): it turns on the `uk`
pack, names two extra fields and lists what stays readable in `strict` mode.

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
(`-M-Dhttp.port=…` changes it); its simulated card processor listens on 127.0.0.1:8082
(`-M-Dprocessor.port=…`).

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
| Mule CE 4.9.0, Java 17 | MUnit (10 tests), and the collection against the Docker image: 21 events | 2026-12-04 |
| CE, `strict` mode with DEBUG payload | two requests against the Docker image | 2026-12-04 |
| CloudHub 2.0, Mule 4.9.17 LTS, Java 17 | the collection; 21 events, all valid against the contract's event schema, `log-request` included | 2026-12-04 |

Not checked: a company policy from a jar here (the connector's own tests cover it on CE), the hash
key from the Secure Configuration Properties module, other runtimes, more than one replica.

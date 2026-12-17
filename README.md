# tenavu-examples

A Mule 4 application that shows what the [tenavu](https://github.com/tenavu) connectors do, in
a payments API where **one id follows a payment** from the request to its settlement. This repository **is** the Mule project: clone it and import it into
Anypoint Studio or open it in Anypoint Code Builder.

| Connector | What it does here | Where to look |
|---|---|---|
| [`tenavu-logger`](https://github.com/tenavu/tenavu-logger) | What happened: one line of JSON per event, with sensitive data masked | [`payments-api.xml`](src/main/mule/payments-api.xml), [`impl/`](src/main/mule/impl), [`tenavu/policy.yaml`](src/main/resources/tenavu/policy.yaml) |
| [`tenavu-errors`](https://github.com/tenavu/tenavu-errors) | What the caller sees: every failure answers an RFC 9457 problem and writes one `error` event | [`common/error-handler.xml`](src/main/mule/common/error-handler.xml), [`tenavu/errors.yaml`](src/main/resources/tenavu/errors.yaml) |
| [`tenavu-audit`](https://github.com/tenavu/tenavu-audit) | Who did what to which record, and the outcome | [`impl/payments.xml`](src/main/mule/impl/payments.xml), [`impl/settlements.xml`](src/main/mule/impl/settlements.xml) |
| [`tenavu-circuit-breaker`](https://github.com/tenavu/tenavu-circuit-breaker) | Stops calling the card processor when its recent failure rate is too high | [`impl/payments.xml`](src/main/mule/impl/payments.xml) (`charge-card`), [`tenavu/errors.yaml`](src/main/resources/tenavu/errors.yaml) (`TENAVU-CIRCUIT-BREAKER:OPEN`) |

All data is fictitious. The card processor, the bank, the database and the queue run inside the
application, so there is nothing to install beside it.

## Import and run

Needs Mule 4.9 or later and Java 17. From the command line, also Maven 3.9 (the Mule plugins do not
work with 3.10).

```bash
git clone https://github.com/tenavu/tenavu-examples.git
```

**Anypoint Studio:** *File > Import > Anypoint Studio > Anypoint Studio project from File System*,
choose the `tenavu-examples` folder, then *Run As > Mule Application*.

**Anypoint Code Builder:** *File > Open Folder*, choose `tenavu-examples`, then *Run and Debug*.

The API answers on `http://localhost:8081/api`. The first build downloads the connectors, so it
takes a while.

The folder [`bruno`](bruno) is a collection for [Bruno](https://www.usebruno.com), with a request for
each case below; choose the environment `local`.

## Follow one id

This payment is accepted, and its settlement fails after the caller has its answer. Send it with an id
of your own:

```bash
curl -i http://localhost:8081/api/payments -H 'X-Correlation-ID: my-first-id' -H 'Content-Type: application/json' -H 'client_id: my-client' -d '{"orderId":"ORDER-1001","amount":25.5,"currency":"GBP","simulate":"settlement-fails","card":{"number":"4111111111111111","expiry":"12/30","cvv":"987","holderName":"Jane Example"}}'
```

The caller sees `201 Created` and nothing else. Now look for `my-first-id` in the console. These are
the main lines, usually in this order (the trace point and the message of each):

```text
server.start    Payment received                  the request, with the card masked
client.start    Card authorisation                the call to the card processor
client.end      Card authorisation                its status and duration
audit           Payment authorised                who, what, which record: success
producer.send   Payment queued for settlement
server.end      Flow finished                     201, what the caller got
consumer.start  Payment to settle                 another flow, after the answer
audit           Payment not settled               failure
error           Error handled                     SETTLEMENT:FAILED, code SET-500, file and line
```

The message is not tried again: it goes to the broker's dead letter queue, as
[`common/global.xml`](src/main/mule/common/global.xml) sets.

To run it again, change the `orderId`: one seen before answers 409.

No flow passes the id along: Mule sends it with the message, and the connectors write it. Two ids help
you search:

- `tenavu.correlation_id` finds everything about **one call**. The caller has it too: it is in the body
  of every error answer.
- `tenavu.business.key`, here the order id, finds everything about **one order**, in all its calls.

| Request, in `bruno/1-follow-one-id` | Answer | What to look for |
|---|---|---|
| `1-approved` | 201 | The whole life of a payment, with two audit lines |
| `2-declined` | 402 `PAY-402` | The same id in the answer, in the `error` event and in the audit |
| `3-settlement-fails` | 201 | The failure above |
| `4-high-payment` | 201 | Events of the levels `TRACE`, `DEBUG` and `WARN` |
| `5-sent-again` | 409 `PAY-409` | One order, two calls: two correlation ids, one business key |
| `6-debug-session` | 201 | The detail of `DEBUG` for this id alone (the request's *Docs* say how to switch it on) |

## tenavu-logger: what happened

| You want | Look at |
|---|---|
| The start of a request, with its business key and content | `server.start` in [`payments-api.xml`](src/main/mule/payments-api.xml) |
| A call with its start, end, duration and status | `log-request` in [`impl/payments.xml`](src/main/mule/impl/payments.xml) |
| The same with nothing in the flow | The two `tenavu.trace` properties of [`config.yaml`](src/main/resources/properties/config.yaml) |
| A message sent to a queue, and received from it | `producer.send` in [`impl/payments.xml`](src/main/mule/impl/payments.xml), `consumer.start` in [`impl/settlements.xml`](src/main/mule/impl/settlements.xml) |
| Levels, and a category with a level of its own | [`impl/risk.xml`](src/main/mule/impl/risk.xml) and [`log4j2.xml`](src/main/resources/log4j2.xml) |
| Fields of your own | `attributes` of *Card authorised* in [`impl/payments.xml`](src/main/mule/impl/payments.xml) |
| The event as a value in the flow | `log-json` in [`impl/settlements.xml`](src/main/mule/impl/settlements.xml): it is added to `settled-payments.jsonl`, in the folder of the property `reconciliations.dir` |

### What is masked

Three layers, each adding to the one before:

| Layer | File | In this example |
|---|---|---|
| Always | none | The card number keeps its last four digits; `cvv`, passwords and tokens are removed |
| The company | [`tenavu/policies/acme-baseline.yaml`](src/main/resources/tenavu/policies/acme-baseline.yaml) | `loyaltyNumber` redacted, `customerReference` hashed, and the United Kingdom pack (`postcode`, `sortCode` and others) |
| The application | [`tenavu/policy.yaml`](src/main/resources/tenavu/policy.yaml) | `extends` the company's; `holderName` redacted, `giftMessage` removed |

What you send, and what `server.start` of `1-approved` has:

```text
"number": "4111111111111111"              "number": "************1111"
"cvv": "987"                              (not there)
"loyaltyNumber": "LOY-778899"             "loyaltyNumber": "[REDACTED]"
"customerReference": "CUST-SYNTHETIC-77"  "customerReference": "hmac:6846120a…"
"holderName": "Jane Example"              "holderName": "[REDACTED]"
"giftMessage": "Happy birthday, Jane"     (not there)
```

The hash needs a key, the property `tenavu.policy.hash_key`; without one the value is `[REDACTED]`.

Requests in `bruno/3-masking`: `secrets` (removed whatever the policy says), `large-body` (an event
that is too large) and `what-can-pass`, **what masking does not catch**: read it before relying on
masking.

## tenavu-errors: what the caller sees

Every error answers the same shape (`code` only when the error's row in `errors.yaml` has one):

```json
{
  "type": "urn:tenavu:problem:payment-declined",
  "title": "Payment declined",
  "status": 402,
  "detail": "The card processor declined the payment.",
  "code": "PAY-402",
  "correlationId": "…",
  "origin": "payments-app"
}
```

### How an error becomes an answer

A declined card, step by step:

1. **Your flow raises the error.** In [`impl/payments.xml`](src/main/mule/impl/payments.xml), an
   `error-mapping` turns the processor's `HTTP:FORBIDDEN` into `PAYMENT:DECLINED`. For a rule of your
   own, use `raise-error`, as
   `PAYMENT:OVER_LIMIT` does in [`impl/risk.xml`](src/main/mule/impl/risk.xml).
2. **The global error handler catches it.** In
   [`common/error-handler.xml`](src/main/mule/common/error-handler.xml), the operation
   `tenavu-errors:handle` looks for the error type in your table.
3. **Your table says what to answer.** It is
   [`src/main/resources/tenavu/errors.yaml`](src/main/resources/tenavu/errors.yaml), always at that path:

   ```yaml
   PAYMENT:DECLINED:
     status: 402
     slug: payment-declined
     title: Payment declined
     detail: The card processor declined the payment.
     code: PAY-402
   ```

4. **The listener sends it.** The `http:error-response` of
   [`payments-api.xml`](src/main/mule/payments-api.xml) sends the status, body and headers that the
   handler left in variables.

To add an error, raise it in a flow and add its row to `errors.yaml`. The handler does not change.

### Your errors, the company's and the connector's

An error is looked up in three tables. For the same key, the first one wins:

1. **The application:** [`tenavu/errors.yaml`](src/main/resources/tenavu/errors.yaml), your business errors.
2. **The company:** [`tenavu/errors/acme-errors.yaml`](src/main/resources/tenavu/errors/acme-errors.yaml),
   named in its `extends`.
3. **The connector:** APIkit's errors, timeouts, refused connections and failed HTTP backends need no row.

Among the rows of the application and the company, an exact type (`HTTP:TIMEOUT`) wins over
`*:TIMEOUT`. A row `ANY` is tried last, after the connector's table.

| Request | Answer | Where the answer comes from |
|---|---|---|
| `2-errors/over-limit` | 422 `PAY-422` | The application. Its `errors` member says which field to correct: the flow sets `tenavuErrorList` |
| `2-errors/invalid` | 400 | The connector: an APIkit error |
| `2-errors/processor-error` | 502 | The connector: a failed backend |
| `2-errors/processor-timeout` | 504 `ACME-504` | The company: its own code on a timeout |
| `2-errors/circuit-open` | 503 `CB-503` | The circuit breaker: the processor is not called |
| `4-transfers/rejected-transfer` | 422 `TRF-422` | The application: a SOAP fault that is a refusal. Its reason, which names the account, is in no answer and no event |

The connector also ships this handler ready to import, in place of the one in step 2 and of the
`tenavu-errors:config`: see *With tenavu-logger* in
[its README](https://github.com/tenavu/tenavu-errors#with-tenavu-logger). Then also set
`defaultErrorHandler-ref="tenavu-errors"`, the name of the shipped handler.

## tenavu-audit: who did what

Each `tenavu-audit:audit` writes one line: the action, the type and id of the record, the outcome
(`success`, `failure` or `denied`), the client, the user and a message.

| Action | When | File |
|---|---|---|
| `authorise payment` | The card is approved, declined (`denied`) or cannot be charged (`failure`) | [`impl/payments.xml`](src/main/mule/impl/payments.xml) |
| `settle payment` | The payment is settled, or not | [`impl/settlements.xml`](src/main/mule/impl/settlements.xml) |
| `submit transfer` | The bank accepts, refuses or fails | [`impl/transfers.xml`](src/main/mule/impl/transfers.xml) |

- **The user** is `[REDACTED]` unless `releaseUserId` is `true` in
  [`common/global.xml`](src/main/mule/common/global.xml). Here it is `true` only in `config-local.yaml`.
- **The fields are fixed.** To record more about the payment, such as the amount or the branch, put it
  in `attributes` of a log event next to the audit, as *Card authorised* does: the same id joins them.

## A company's files

The two `acme` files are in this project so that you can read them. A real company publishes them once,
in a jar with the same paths (`tenavu/policies/` and `tenavu/errors/`), and each application adds that
jar as a dependency and keeps only its own `policy.yaml` and `errors.yaml`.

## The project

```text
src/main/mule/
  payments-api.xml         the listener, the APIkit router and one flow per operation
  common/global.xml        properties and connector configurations
  common/error-handler.xml the global error handler, which calls tenavu-errors
  impl/                    what each operation does
  mocks/                   the simulated card processor and bank
src/main/resources/
  api/payments-api.raml    the API
  properties/              config.yaml, and config-<mule.env>.yaml per environment
  tenavu/errors.yaml       what each error of the application answers
  tenavu/policy.yaml       what the logger masks in this application
  tenavu/errors/           the company's errors
  tenavu/policies/         the company's masking rules
src/test/munit/            the tests
bruno/                     the requests
.docker/                   optional: Mule CE in Docker
```

## tenavu-circuit-breaker: stop calling a failing peer

The card authorisation call in `charge-card` sits inside
`tenavu-circuit-breaker:execute` with key `card-processor`. Timeouts, refused connections and
HTTP 500 from the processor count as circuit failures; a declined card (`PAYMENT:DECLINED`) does
not. When the circuit is open, the call is not attempted and the API answers `503` with code
`CB-503` (`TENAVU-CIRCUIT-BREAKER:OPEN` in [`errors.yaml`](src/main/resources/tenavu/errors.yaml)).

The numbers are properties, in the `circuit` block of each environment's file. In
[`config-dev.yaml`](src/main/resources/properties/config-dev.yaml): over the last 20 calls, once 10
were made, more than 50 % failed opens the circuit for 30 s. On your machine,
[`config-local.yaml`](src/main/resources/properties/config-local.yaml) makes them small: run
`2-errors/processor-error` five times, then `2-errors/circuit-open` answers `503` at once,
without calling the processor; 10 s later, a good payment closes the circuit again. The MUnit test
`circuit-opens-and-closes` does the same with a 1 s wait. The block is not in `config.yaml`: Mule
takes a key that is in both files from `config.yaml`, so an environment could not change it.

The state of the circuit is kept in the runtime's persistent Object Store, which CloudHub 2.0
shares across the replicas of an application: one replica that sees the failures opens the circuit
for all of them.

## Use the connectors in your own application

1. Copy the `<parent>` and the four `com.tenavu` dependencies from [`pom.xml`](pom.xml). The parent,
   `tenavu-app-parent`, and the connectors are on Maven Central, so no other repository is needed for them;
   the parent gives the dependencies their versions, so they have none. Mind the names: `tenavu-logger-connector`, `tenavu-errors-connector`
   (with an *s*), `tenavu-audit-connector` and `tenavu-circuit-breaker-connector`.
2. Copy the `tenavu` and `audit` properties of [`config.yaml`](src/main/resources/properties/config.yaml) and
   [`config-local.yaml`](src/main/resources/properties/config-local.yaml), and put your values: step 4
   reads them, and without `tenavu.environment.name` the application does not deploy.
3. Copy [`common/error-handler.xml`](src/main/mule/common/error-handler.xml), and give each listener
   the `http:error-response` block of [`payments-api.xml`](src/main/mule/payments-api.xml). Put your
   errors in `src/main/resources/tenavu/errors.yaml`.
4. Add the `tenavu-logger:config`, `tenavu-errors:config`, `tenavu-audit:config` and
   `tenavu-circuit-breaker:config` of [`common/global.xml`](src/main/mule/common/global.xml).

If Maven does not find a connector, check the name, and that your `settings.xml` has no mirror that
catches every repository (`<mirrorOf>*</mirrorOf>`).

## CloudHub 2.0

Deploy it as any application, with the runtime property `mule.env=dev`. To see `customerReference`
hashed instead of redacted, also set `tenavu.policy.hash_key`, as a protected property. The URL has
no authentication: send test data only, and delete the application when you are done.

## Mule Community Edition

The application uses no Enterprise feature, so it runs on both runtimes, and its tests run on Mule
CE. That is why it has no `ee:transform`: it uses `set-payload` and `set-variable` with DataWeave.

```bash
mvn clean verify
```

To run it on Mule CE without Studio, with Docker:

```bash
mvn clean package
```

```bash
docker compose -f .docker/compose.yaml up --build
```

## License

Apache License 2.0, see [LICENSE](LICENSE).

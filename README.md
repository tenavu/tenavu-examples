# tenavu-examples

A Mule 4 application that shows the three [tenavu](https://github.com/tenavu) connectors working
together in a payments API. This repository **is** the Mule project: clone it and import it into
Anypoint Studio or open it in Anypoint Code Builder.

| Connector | What it does here | Where to look |
|---|---|---|
| [`tenavu-logger`](https://github.com/tenavu/tenavu-logger) | One line of JSON per event, with sensitive data masked | [`payments-api.xml`](src/main/mule/payments-api.xml), [`impl/`](src/main/mule/impl), [`tenavu/policy.yaml`](src/main/resources/tenavu/policy.yaml) |
| [`tenavu-errors`](https://github.com/tenavu/tenavu-errors) | One error handler: every failure answers an RFC 9457 problem and writes one `error` event | [`common/error-handler.xml`](src/main/mule/common/error-handler.xml), [`tenavu/errors.yaml`](src/main/resources/tenavu/errors.yaml) |
| [`tenavu-audit`](https://github.com/tenavu/tenavu-audit) | Who did what to which record, and the outcome | [`impl/payments.xml`](src/main/mule/impl/payments.xml), [`impl/transfers.xml`](src/main/mule/impl/transfers.xml) |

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

Send a payment:

```bash
curl -i http://localhost:8081/api/payments -H 'Content-Type: application/json' -H 'client_id: my-client' -d '{"orderId":"ORDER-1001","amount":25.5,"currency":"GBP","card":{"number":"4111111111111111","expiry":"12/30","cvv":"987","holderName":"Jane Example"}}'
```

Send it a second time to see an error: `409`, with code `PAY-409`. Or open the folder
[`bruno`](bruno) as a collection in [Bruno](https://www.usebruno.com), environment `local`: it has a
request for each case below.

## What to try

| Request | Answer | What it shows |
|---|---|---|
| `payments/approved` | 201 | Database, HTTP and JMS calls logged; the card masked; audit `success` |
| `payments/declined` | 402 `PAY-402` | `error-mapping` to an error of the application, with its row in `errors.yaml`; audit `denied` |
| `payments/duplicate` | 409 `PAY-409` | `raise-error` with its row in `errors.yaml`; the card is not charged again |
| `payments/invalid` | 400 | An APIkit error, with no row of the application |
| `payments/processor-error` | 502 | A failed backend, with no row of the application; audit `failure` |
| `payments/processor-timeout` | 504 | A backend that does not answer in time |
| `settlements/settle` | 200 or 204 | A payment taken off the queue, or an empty queue |
| `transfers/bank-transfer` | 202 | A SOAP call; United Kingdom bank data masked |
| `transfers/rejected-transfer` | 422 `TRF-422` | A SOAP fault that is a refusal, audit `denied`; its reason, which names the account, is in no answer and no event |
| `transfers/reconciliation-*` | 202, 200 or 404 | A file written and read back |
| `other/secrets`, `other/large-body` | 202 | Secrets removed; an event that is too large |
| `other/what-can-pass` | 202 | **What masking does not catch.** Read it before relying on masking |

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

## How an error becomes an answer

A declined card, step by step:

1. **Your flow raises the error.** In [`impl/payments.xml`](src/main/mule/impl/payments.xml), an
   `error-mapping` turns the processor's `HTTP:FORBIDDEN` into `PAYMENT:DECLINED`. For a rule of your
   own, use `raise-error`, as `PAYMENT:DUPLICATE` does.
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
APIkit's errors, timeouts, refused connections and failed HTTP backends need no row.

The connector also ships this handler ready to import, in place of the one in step 2 and of the
`tenavu-errors:config`: see *With tenavu-logger* in
[its README](https://github.com/tenavu/tenavu-errors#with-tenavu-logger).

## The events

The console shows the events. Those of one request share `tenavu.correlation_id`, and those of one
payment `tenavu.business.key`.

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
  tenavu/policy.yaml       what the logger masks
src/test/munit/            the tests
bruno/                     the requests
.docker/                   optional: Mule CE in Docker
```

## Use the connectors in your own application

1. Copy the three `com.tenavu` dependencies and the `central-snapshots` repository from
   [`pom.xml`](pom.xml). Mind the names: `tenavu-logger-connector`, `tenavu-errors-connector` (with an
   *s*) and `tenavu-audit-connector`. There is no release yet, only `1.0.0-SNAPSHOT`.
2. Copy the `tenavu` properties of [`config.yaml`](src/main/resources/properties/config.yaml) and
   [`config-local.yaml`](src/main/resources/properties/config-local.yaml), and put your values: step 4
   reads them, and without `tenavu.environment.name` the application does not deploy.
3. Copy [`common/error-handler.xml`](src/main/mule/common/error-handler.xml), and give each listener
   the `http:error-response` block of [`payments-api.xml`](src/main/mule/payments-api.xml). Put your
   errors in `src/main/resources/tenavu/errors.yaml`.
4. Add the `tenavu-logger:config`, `tenavu-errors:config` and `tenavu-audit:config` of
   [`common/global.xml`](src/main/mule/common/global.xml).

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

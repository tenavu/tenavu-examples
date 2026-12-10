# What the connectors cost per request

One small flow (`bench.xml`), once per variant; the cost of an element is its variant minus the one
without it. `run.sh` sends one request at a time (`ab`), after 3000 warm-up requests, 5000 per round,
three interleaved rounds.

## 2026-12-10, Mule CE 4.9.0, Java 17

Connectors `1.0.0-SNAPSHOT`, x86-64 container emulated on an Apple Silicon Mac, console logging with
`AsyncLogger`. Compare the differences; the absolute times are not those of a server.

| Variant | Median of the round means | Added |
|---|---|---|
| no logging | 0.459 ms | |
| 2 `<logger>` (Mule) | 0.480 ms | +0.021 ms |
| 2 `tenavu-logger:log` (`server.start`, `server.end`) | 0.580 ms | +0.121 ms |
| 1 `tenavu-audit:audit` | 0.501 ms | +0.042 ms |
| a failed request, Mule's default handler | 0.495 ms | |
| a failed request, `tenavu-errors` handler and its error event | 0.720 ms | +0.225 ms |
| an HTTP call (to itself) | 0.640 ms | |
| the call with 2 `<logger>` | 0.667 ms | +0.027 ms |
| the call in `tenavu-logger:log-request` | 0.804 ms | +0.164 ms |

Automatic events on (`tenavu.trace.flows.enabled` and `tenavu.trace.calls.enabled` set to `true`), in
a second container: the request without a call took
0.511 ms (+0.05 ms over "no logging"); the request with a call took 0.99 to 1.43 ms across the rounds,
too unstable to give a figure.

The per-round results were not kept, so the table has no spread: take a difference of a few
hundredths of a millisecond as noise.

What is not equal in the comparison: `<logger>` writes a short text; a tenavu event is one JSON line
with some twenty fields, masked by the data policy. `AsyncLogger` writes off the request thread, so
the cost of the output is mostly not in these times. One thread: nothing here says how they behave
under load, and nothing was measured on CloudHub.

## Run it

Deploy the application (`mvn -f bench/pom.xml clean package`) to a standalone Mule CE, then:

```sh
BASE=http://127.0.0.1:8081 sh bench/run.sh explicit baseline mule-logger tenavu-logger call call-log-request call-mule-logger audit error-default error-tenavu
```

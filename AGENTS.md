# tenavu-examples: project context

Example Mule 4 applications that exercise the tenavu connectors before and after their releases.
`payments-app/` (the logger alone) and `orders-exp-api/`, `orders-prc-api/`, `orders-sys-api/` (the
three connectors together; see `layers/README.md`). `bench/` times the connectors (`bench/README.md`).

Stack: Mule 4, Java 17, Maven, MUnit, Docker, GitHub Actions
Standards: none
Delivery: E reference
Integration branch: `main`
Data: none (fictitious data only)
Spec: none
Tracker: Linear brunosouzas, team SW, label mulesoft
Approver: brunosouzas
Docs: README.md, AGENTS.md; external: brain vault 10-personal/projects/mulesoft/tenavu/
Article: none

- Build: `sh scripts/install-connector.sh`, then `mvn -f payments-app/pom.xml clean verify`
- Test: the build, then `sh scripts/check-no-ee.sh`; the Bruno collection against a running app; for the layers, `sh layers/scripts/fetch-contract.sh` and `uv run --with jsonschema python layers/scripts/check.py` after `scenarios.sh`
- Run locally: `docker compose up --build` after the build; the three layers: `sh layers/scripts/build.sh`, then `docker compose -f layers/compose.yaml up --build -d` and `sh layers/scripts/scenarios.sh`
- Deliver and verify: not applicable (nothing is released from here)

## Rules for this repository

- Mule CE only: public repositories, no credential, no licence, no enterprise element or artifact.
  `scripts/check-no-ee.sh` is part of the checks. The Maven settings in `.mvn/` have no server.
- Fictitious data only, and only published test card numbers.
- No secret in the repository: the hash key and the CloudHub credential come from outside.
- `connector.ref` is the `tenavu-logger` commit under test; moving it is its own change, with the
  scenarios run again.

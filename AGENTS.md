# tenavu-examples: project context

One Mule 4 application, at the root of the repository, that shows `tenavu-logger`, `tenavu-errors`,
`tenavu-audit` and `tenavu-circuit-breaker` together. Its reader is a Mule developer who imports it
into Anypoint Studio or Anypoint Code Builder.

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

- Build and test: `mvn clean verify`, with Maven 3.9, Java 17 and a settings file that has public repositories only (`-s <file>`)
- Run locally: Studio, Code Builder, or `.docker/` (README, "Mule Community Edition"); then the `bruno` collection, environment `local`
- Deliver and verify: not applicable (nothing is released from here)

## Rules for this repository

- It stays one importable Mule project: no second application, no shell script, nothing at the root
  that a Mule project does not have, apart from `bruno/` and `.docker/`. Labs, benchmarks and
  applications that only test the connectors go to
  [`tenavu-tests`](https://github.com/tenavu/tenavu-tests).
- Mule CE only: public repositories, no credential, no licence, no enterprise element or artifact.
  CI checks it.
- Fictitious data only, and only published test card numbers.
- No secret in the repository: the hash key comes from outside.

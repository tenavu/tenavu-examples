#!/bin/sh
# Builds the three applications (Java 17, Maven 3.9: `mise install`). The connectors are the SNAPSHOTs
# of the Central Portal; the first build downloads everything and takes a while.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
for app in orders-sys-api orders-prc-api orders-exp-api; do
  mvn -B -ntp -q -f "$app/pom.xml" clean package
  echo "built $app"
done

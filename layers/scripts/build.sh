#!/bin/sh
# Builds the three applications (Java 17, Maven 3.9: `mise install`). The connectors are the SNAPSHOTs
# of the Central Portal; the first build downloads everything and takes a while.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
# A local repository of their own: scripts/install-connector.sh installs the pinned, older tenavu-logger
# under the same 1.0.0-SNAPSHOT version, which would hide the published one these applications use.
repo="$root/.build/m2-layers"
for app in orders-sys-api orders-prc-api orders-exp-api; do
  mvn -B -ntp -q -Dmaven.repo.local="$repo" -f "$app/pom.xml" clean package
  echo "built $app"
done

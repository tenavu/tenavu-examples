#!/bin/sh
# Builds tenavu-logger at the commit in connector.ref and installs it into .build/m2, the examples'
# own Maven repository, or into the one EXAMPLES_REPO names. Needed while the connector is not
# published. Java 17 and Maven 3.9.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
ref=$(cat "$root/connector.ref")
dir="$root/.build/tenavu-logger"
case $ref in *[!0-9a-f]*) echo "connector.ref is not a commit SHA" >&2; exit 1 ;; esac
[ "${#ref}" -eq 40 ] || { echo "connector.ref is not a full commit SHA" >&2; exit 1; }
[ -d "$dir/.git" ] || git clone -q https://github.com/tenavu/tenavu-logger.git "$dir"
git -C "$dir" fetch -q origin
git -C "$dir" checkout -q --force --detach "$ref"
git -C "$dir" clean -qfdx
# The examples' own local repository, apart from yours: nothing already cached there is used.
(cd "$dir" && mvn -B -q -Dmaven.repo.local="${EXAMPLES_REPO:-$root/.build/m2}" clean install -Dmaven.test.skip=true -DskipTests -DskipITs -DskipMunitTests -Dinvoker.skip=true)
echo "tenavu-logger installed from $ref"

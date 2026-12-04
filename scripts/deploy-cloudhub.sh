#!/bin/sh
# Publishes the application to your organisation's Exchange and deploys it to CloudHub 2.0.
# Run scripts/install-connector.sh first. Needs:
#   ANYPOINT_ORG_ID   your business group id
#   MAVEN_SETTINGS    a Maven settings file whose server "anypoint-exchange-v3" holds your credential
# Optional: CLOUDHUB_ENVIRONMENT (Sandbox), CLOUDHUB_TARGET (Cloudhub-US-East-2),
#   CLOUDHUB_APPLICATION (tenavu-payments-example), CLOUDHUB_LOG_FORMAT (json or text, default json),
#   TENAVU_HASH_KEY (a random one when unset).
# The application gets a public URL with no authentication: send test data only, delete it after.
set -eu
: "${ANYPOINT_ORG_ID:?set ANYPOINT_ORG_ID}"
: "${MAVEN_SETTINGS:?set MAVEN_SETTINGS}"
case $ANYPOINT_ORG_ID in *[!0-9a-f-]*) echo "ANYPOINT_ORG_ID is not a business group id" >&2; exit 1 ;; esac
root=$(cd "$(dirname "$0")/.." && pwd)
work="$root/.build/cloudhub"
rm -rf "$work"
mkdir -p "$work"
cp -R "$root/payments-app/pom.xml" "$root/payments-app/mule-artifact.json" "$root/payments-app/src" "$work/"
# Exchange only takes an asset under the organisation's id as its groupId.
sed "s|<groupId>com.tenavu.examples</groupId>|<groupId>$ANYPOINT_ORG_ID</groupId>|" "$work/pom.xml" > "$work/pom.tmp"
mv "$work/pom.tmp" "$work/pom.xml"
cd "$root"
# Read by the pom from the environment, so that it is not on a command line.
TENAVU_HASH_KEY=${TENAVU_HASH_KEY:-$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')}
export TENAVU_HASH_KEY
run() {
  mvn -B -s "$MAVEN_SETTINGS" -f "$work/pom.xml" -Pcloudhub clean deploy -DskipMunitTests \
    -Danypoint.org="$ANYPOINT_ORG_ID" \
    -Dcloudhub.environment="${CLOUDHUB_ENVIRONMENT:-Sandbox}" \
    -Dcloudhub.target="${CLOUDHUB_TARGET:-Cloudhub-US-East-2}" \
    -Dcloudhub.application="${CLOUDHUB_APPLICATION:-tenavu-payments-example}" \
    -Dcloudhub.log.format="${CLOUDHUB_LOG_FORMAT:-json}" "$@"
}
# First publishes the application to Exchange, then deploys what was published.
run
run -DmuleDeploy

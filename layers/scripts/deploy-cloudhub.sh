#!/bin/sh
# Publishes the three applications to Exchange and deploys them to CloudHub 2.0, system first: each
# layer needs the public host of the one below.
#   ANYPOINT_CLIENT_ID_AND_SECRET='<client id>~?~<secret>' MAVEN_SETTINGS=<your settings> sh deploy-cloudhub.sh
# Optional: CLOUDHUB_ENVIRONMENT (default Sandbox), SUFFIX (the applications' names end in it).
# WARNING: every application gets a public URL with NO authentication and logs at DEBUG with payloads
# until you delete it (only the debug session ends, after 23 hours). Fictitious data only, and delete
# the three applications after the test (layers/README.md, "CloudHub").
set -eu
: "${MAVEN_SETTINGS:?set MAVEN_SETTINGS}"
root=$(cd "$(dirname "$0")/../.." && pwd)
here="$root/layers/scripts"
suffix=${SUFFIX:-$(od -An -N3 -tx1 /dev/urandom | tr -d ' \n')}
org=$(python3 -I "$here/cloudhub.py" org-id)
until=$(python3 -I -c 'import datetime as d; print((d.datetime.now(d.timezone.utc)+d.timedelta(hours=23)).strftime("%Y-%m-%dT%H:%M:%SZ"))')
repo="$root/.build/m2-layers"
sys_host=unset prc_host=unset
for layer in sys prc exp; do
  name="tenavu-orders-$layer-$suffix"
  work="$root/.build/cloudhub/$layer"
  rm -rf "$work" && mkdir -p "$work"
  cp -R "$root/orders-$layer-api/pom.xml" "$root/orders-$layer-api/mule-artifact.json" "$root/orders-$layer-api/src" "$work/"
  # Exchange only takes an asset under the organisation's id as its groupId.
  sed "s|<groupId>com.tenavu.examples</groupId>|<groupId>$org</groupId>|" "$work/pom.xml" > "$work/pom.tmp"
  mv "$work/pom.tmp" "$work/pom.xml"
  run() {
    mvn -B -ntp -s "$MAVEN_SETTINGS" -Dmaven.repo.local="$repo" -f "$work/pom.xml" -Pcloudhub clean deploy \
      -Danypoint.org="$org" -Dcloudhub.environment="${CLOUDHUB_ENVIRONMENT:-Sandbox}" -Dcloudhub.application="$name" -Dcloudhub.debug.until="$until" \
      -Dcloudhub.sys.host="$sys_host" -Dcloudhub.prc.host="$prc_host" "$@"
  }
  run
  run -DmuleDeploy
  url=$(python3 -I "$here/cloudhub.py" url "$name")
  echo "$name $url"
  host=${url#https://}; host=${host%%/*}
  case $layer in sys) sys_host=$host ;; prc) prc_host=$host ;; esac
done
echo "EXP_URL=${url%/}/api"

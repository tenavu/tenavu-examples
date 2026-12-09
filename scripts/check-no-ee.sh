#!/bin/sh
# Fails when an example uses something that needs a Mule Enterprise licence: they run on Mule CE
# from public repositories. Run it after the build: it also checks what each application packaged.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
found=0
report() { echo "Enterprise-only: $1" >&2; found=1; }

# search <pattern> <paths...>: prints the matches; a grep error stops the check.
search() {
  pattern=$1
  shift
  rc=0
  grep -rnE --exclude-dir=target --exclude=check-no-ee.sh "$pattern" "$@" || rc=$?
  [ "$rc" -le 1 ] || { echo "check-no-ee: grep failed" >&2; exit 2; }
  [ "$rc" -ne 0 ]
}

ee='mulesoft\.org/schema/mule/(ee|batch|api-gateway|tracking|secure-properties)|<(ee|batch|api-gateway|tracking|secure-properties):'
ee="$ee"'|MULE_EE|<groupId>com\.mulesoft\.(mule|anypoint|connectors|modules|services)|nexus-ee|releases-ee|ci-releases'

apps=0
for descriptor in */mule-artifact.json; do
  [ -f "$descriptor" ] || continue
  app=${descriptor%/mule-artifact.json}
  apps=$((apps + 1))
  search "$ee" "$app/pom.xml" "$descriptor" "$app/src" || report "a namespace, element, product or group in $app"
  if [ ! -d "$app/target/repository" ]; then
    report "$app is not packaged, so its libraries were not checked: build it first"
  else
    # MUnit is test scope and is never packaged: nothing under com/mulesoft belongs there.
    for group in "$app"/target/repository/com/mulesoft/*; do
      [ ! -e "$group" ] || report "$group in the packaged application"
    done
  fi
done
[ "$apps" -gt 0 ] || report "no application found to check"
search "$ee" .mvn docker compose.yaml layers/compose.yaml layers/scripts scripts .github || report "a repository or product above"
search '<(server|mirror|profile|repository|pluginRepository|proxy)>' .mvn || report "the build's settings must have no server, mirror, profile, repository or proxy"

[ "$found" -eq 0 ] && echo "No Mule Enterprise element or artifact found in $apps application(s)."
exit "$found"

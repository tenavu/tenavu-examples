#!/bin/sh
# Downloads the schemas of tenavu-contract at the commit in layers/contract.ref into .build/contract/
# (the validation of the events and bodies reads them there). The three connectors point at the same
# commit of the contract; the commit here is the one this example validates against.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
ref=$(cat "$here/contract.ref")
case $ref in *[!0-9a-f]*) echo "contract.ref is not a commit SHA" >&2; exit 1 ;; esac
[ "${#ref}" -eq 40 ] || { echo "contract.ref is not a full commit SHA" >&2; exit 1; }
dest="$here/../.build/contract"
mkdir -p "$dest"
for f in log-event problem; do
  curl -fsSL --retry 3 -o "$dest/$f.schema.json" "https://raw.githubusercontent.com/tenavu/tenavu-contract/$ref/schemas/$f.schema.json"
done
echo "contract schemas at $ref in $dest"

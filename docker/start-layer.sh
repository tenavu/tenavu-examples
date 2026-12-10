#!/bin/sh
# Starts Mule in the foreground for one layer of the three-layer example. Every environment variable
# named APP_<NAME> becomes the system property <name>, in lower case with "_" as "." and "__" as "_", and a system
# property wins over app.properties: APP_SYS_HOST=orders-sys-api sets sys.host. TENAVU_LOG_LEVEL
# sets tenavu.log.level (DEBUG shows the DEBUG events).
set -eu
set --
for entry in $(env | grep '^APP_' || true); do
  name=$(printf '%s' "${entry%%=*}" | sed 's/^APP_//' | tr 'A-Z_' 'a-z.' | sed 's/\.\./_/g')
  set -- "$@" "-M-D${name}=${entry#*=}"
done
[ -z "${TENAVU_LOG_LEVEL:-}" ] || set -- "$@" "-M-Dtenavu.log.level=$TENAVU_LOG_LEVEL"
exec /opt/mule/bin/mule "$@"

#!/bin/sh
# Starts Mule in the foreground, passing the tenavu settings that are set in the environment as
# system properties (they win over app.properties).
set -eu
set --
[ -z "${TENAVU_ENVIRONMENT_NAME:-}" ] || set -- "$@" "-M-Dtenavu.environment.name=$TENAVU_ENVIRONMENT_NAME"
[ -z "${TENAVU_POLICY_MODE:-}" ] || set -- "$@" "-M-Dtenavu.policy.mode=$TENAVU_POLICY_MODE"
[ -z "${TENAVU_PAYLOAD_ENABLED:-}" ] || set -- "$@" "-M-Dtenavu.payload.enabled=$TENAVU_PAYLOAD_ENABLED"
[ -z "${TENAVU_LOG_FORMAT:-}" ] || set -- "$@" "-M-Dtenavu.log.format=$TENAVU_LOG_FORMAT"
[ -z "${TENAVU_LOG_LEVEL:-}" ] || set -- "$@" "-M-Dtenavu.log.level=$TENAVU_LOG_LEVEL"
# A demonstration key only: a real one comes from your secret store.
[ -z "${TENAVU_HASH_KEY:-}" ] || set -- "$@" "-M-Dtenavu.policy.hash_key=$TENAVU_HASH_KEY"
exec /opt/mule/bin/mule "$@"

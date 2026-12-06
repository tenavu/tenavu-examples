#!/bin/sh
# Starts Mule in the foreground, passing the tenavu settings that are set in the environment as
# system properties (they win over app.properties).
set -eu
set --
[ -z "${TENAVU_ENVIRONMENT_NAME:-}" ] || set -- "$@" "-M-Dtenavu.environment.name=$TENAVU_ENVIRONMENT_NAME"
[ -z "${TENAVU_POLICY_MODE:-}" ] || set -- "$@" "-M-Dtenavu.policy.mode=$TENAVU_POLICY_MODE"
[ -z "${TENAVU_PAYLOAD_ENABLED:-}" ] || set -- "$@" "-M-Dtenavu.payload.enabled=$TENAVU_PAYLOAD_ENABLED"
[ -z "${TENAVU_LOG_LEVEL:-}" ] || set -- "$@" "-M-Dtenavu.log.level=$TENAVU_LOG_LEVEL"
[ -z "${TENAVU_TRACE_FLOWS_ENABLED:-}" ] || set -- "$@" "-M-Dtenavu.trace.flows.enabled=$TENAVU_TRACE_FLOWS_ENABLED"
[ -z "${TENAVU_TRACE_CALLS_ENABLED:-}" ] || set -- "$@" "-M-Dtenavu.trace.calls.enabled=$TENAVU_TRACE_CALLS_ENABLED"
[ -z "${TENAVU_SUMMARY_ENABLED:-}" ] || set -- "$@" "-M-Dtenavu.summary.enabled=$TENAVU_SUMMARY_ENABLED"
# A debug session: the correlation ids (or business keys, or client ids) to follow, and when it ends.
# The connector refuses an end more than 24 hours ahead, and a list with no end, so both come together.
[ -z "${TENAVU_DEBUG_CORRELATION_IDS:-}" ] || set -- "$@" "-M-Dtenavu.debug.correlation_ids=$TENAVU_DEBUG_CORRELATION_IDS"
[ -z "${TENAVU_DEBUG_BUSINESS_KEYS:-}" ] || set -- "$@" "-M-Dtenavu.debug.business_keys=$TENAVU_DEBUG_BUSINESS_KEYS"
[ -z "${TENAVU_DEBUG_UNTIL:-}" ] || set -- "$@" "-M-Dtenavu.debug.until=$TENAVU_DEBUG_UNTIL"
# A demonstration key only: a real one comes from your secret store.
[ -z "${TENAVU_HASH_KEY:-}" ] || set -- "$@" "-M-Dtenavu.policy.hash_key=$TENAVU_HASH_KEY"
exec /opt/mule/bin/mule "$@"

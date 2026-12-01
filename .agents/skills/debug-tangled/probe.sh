#!/usr/bin/env bash
# Probe both public HTTPS services; an optional IP overrides only DNS.
set -euo pipefail
if (( $# > 1 )); then echo 'Usage: probe.sh [IP]' >&2; exit 2; fi
failed=0
for service in knot spindle; do
    host=$service.babariviere.com
    args=()
    if (( $# == 1 )); then args=(--resolve "$host:443:$1"); fi
    case "$service" in
        knot) path=/xrpc/_health; valid='.[0].version | strings | startswith("knot ")' ;;
        spindle) path=/_health; valid='.[0].status == "ok"' ;;
    esac
    if curl -fsS --max-time 6 "${args[@]}" "https://$host$path" |
        jq -es "length == 1 and ($valid)" >/dev/null; then
        echo "$host$path: healthy"
    else
        echo "$host$path: missing or invalid health response" >&2
        failed=1
    fi
done
exit "$failed"

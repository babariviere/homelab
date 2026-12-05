#!/bin/sh
set -eu

# Read the kernel's address, not an optional environment variable. Reject an
# absent or ambiguous tailscale0 address rather than listening on :8586.
ip=$(ip -4 addr show dev tailscale0 | awk '$1 == "inet" {split($2,a,"/"); print a[1]}')
case "$ip" in
    *[!0-9.]*|'') echo "Expected one tailscale0 IPv4 address" >&2; exit 1 ;;
esac
echo "$ip" | awk -F. 'NF == 4 && $1 == 100 && $2 >= 64 && $2 <= 127 {ok=1} END {exit !ok}'

limit=$(cat /config/max-size)
case "$limit" in
    ''|0*|*[!0-9]*) echo "Expected a positive decimal byte limit" >&2; exit 1 ;;
esac

exec /usr/bin/rest-server --listen "$ip:8586" --path /data \
    --append-only --private-repos --max-size "$limit" --htpasswd-file /config/htpasswd \
    --tls --tls-cert /config/cert.pem --tls-key /config/key.pem --tls-min-ver 1.3

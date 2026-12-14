#!/bin/sh
# Regenerate the runtime config from the container environment.
# The shipped image bakes NO backend; the operator sets HINATA_DEFAULT_SERVER in
# the deployment (compose/stack env). Unset/empty ⇒ the app shows /connect.
#
# nginx:alpine runs every executable *.sh in /docker-entrypoint.d before it
# starts nginx, so no custom ENTRYPOINT is needed.
set -eu

: "${HINATA_DEFAULT_SERVER:=}"

# Escape backslash and double-quote so the value stays a valid JS string literal.
esc_server=$(printf '%s' "$HINATA_DEFAULT_SERVER" | sed 's/[\\"]/\\&/g')

cat > /usr/share/nginx/html/config.js <<EOF
// Generated at container start from \$HINATA_DEFAULT_SERVER — do not edit.
window.hinataDefaultServer = "${esc_server}";
EOF

echo "hinata: config.js -> hinataDefaultServer='${HINATA_DEFAULT_SERVER}'"

# --- Hinata Connect domain-control challenge --------------------------------
# The Connect gateway proves the operator controls BOTH registered origins (API
# + web) by fetching /.well-known/hinata-connect-challenge before it enables
# the deep-link web fallback. The API server serves the nonce itself; this web
# container simply proxies that one path through to the configured backend, so
# both origins answer with the same value. Only generated when a backend is
# configured and the include is referenced by nginx.conf.
CHALLENGE_CONF=/etc/nginx/conf.d/hinata-challenge.inc
API_ORIGIN=$(printf '%s' "$HINATA_DEFAULT_SERVER" | sed 's#/*$##')
#
# nginx resolves a host written straight into proxy_pass once at start and
# refuses to start when that fails. The API name may not resolve yet (DNS not
# set up, a test domain, a cluster that comes up in any order), so the origin
# goes through a variable and is resolved per request with the container's own
# DNS server instead.
#
# Only a plain origin goes into the nginx config, so the value can never carry
# a directive of its own; anything else leaves the challenge to the app's 404.
if [ -n "$API_ORIGIN" ] && ! printf '%s' "$API_ORIGIN" |
  grep -Eq '^https?://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$'; then
  echo "hinata: challenge proxy off, HINATA_DEFAULT_SERVER is not a plain origin" >&2
  API_ORIGIN=
fi
if [ -n "$API_ORIGIN" ]; then
  # A link-local nameserver's zone (fe80::1%eth0) is no address nginx reads.
  RESOLVER=$(awk '/^nameserver/ { sub(/%.*/, "", $2); print $2; exit }' /etc/resolv.conf 2>/dev/null || true)
  case "$RESOLVER" in
    "") RESOLVER=127.0.0.11 ;;
    *:*) RESOLVER="[$RESOLVER]" ;;
  esac
  cat > "$CHALLENGE_CONF" <<EOF
# Generated at container start from \$HINATA_DEFAULT_SERVER — do not edit.
location = /.well-known/hinata-connect-challenge {
    resolver ${RESOLVER} valid=60s;
    set \$hinata_api_origin "${API_ORIGIN}";
    proxy_pass \$hinata_api_origin/.well-known/hinata-connect-challenge;
    proxy_ssl_server_name on;
    proxy_ssl_verify on;
    proxy_ssl_verify_depth 3;
    proxy_ssl_trusted_certificate /etc/ssl/certs/ca-certificates.crt;
    proxy_set_header Host \$proxy_host;
    proxy_connect_timeout 4s;
    proxy_read_timeout 4s;
    add_header Cache-Control "no-store";
}
EOF
  echo "hinata: challenge proxy -> ${API_ORIGIN} (resolver ${RESOLVER})"
else
  # No backend configured: keep the include valid but empty (404 via SPA route).
  : > "$CHALLENGE_CONF"
fi

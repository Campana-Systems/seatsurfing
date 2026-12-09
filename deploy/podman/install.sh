#!/usr/bin/env bash
# Builds the Seatsurfing image with Podman and installs it as a Quadlet systemd service.
#
# Run from anywhere inside the repo, as a normal user (rootless, ~/.config/containers/systemd)
# or as root (/etc/containers/systemd). Re-running rebuilds the image and restarts the
# service; existing secrets are kept.
#
# Settings (override via environment):
#   POSTGRES_URL   required, e.g. postgres://seatsurfing:pw@db.internal:5432/seatsurfing?sslmode=require
#   PUBLIC_DOMAIN  required, host name users reach Seatsurfing on, e.g. apps.example.com
#   URL_PREFIX     optional path prefix, e.g. /seatsurfing (baked into the image)
#   PUBLISH        host bind for the HTTP port (default 0.0.0.0:8080; use 127.0.0.1:<port> if HAProxy is on the same host)
#   PUBLIC_SCHEME  / PUBLIC_PORT  as seen by users (default https / 443)
#   IMAGE          image name (default localhost/seatsurfing:latest)
#
# Example:
#   POSTGRES_URL='postgres://...' PUBLIC_DOMAIN=apps.example.com URL_PREFIX=/seatsurfing ./deploy/podman/install.sh
set -euo pipefail

: "${POSTGRES_URL:?set POSTGRES_URL}"
: "${PUBLIC_DOMAIN:?set PUBLIC_DOMAIN}"
URL_PREFIX="${URL_PREFIX:-}"
PUBLISH="${PUBLISH:-0.0.0.0:8080}"
PUBLIC_SCHEME="${PUBLIC_SCHEME:-https}"
PUBLIC_PORT="${PUBLIC_PORT:-443}"
IMAGE="${IMAGE:-localhost/seatsurfing:latest}"
NAME=seatsurfing

for cmd in podman openssl systemctl git; do
  command -v "$cmd" >/dev/null || { echo "missing: $cmd" >&2; exit 1; }
done
if [[ -n "$URL_PREFIX" && ! "$URL_PREFIX" =~ ^/[A-Za-z0-9._~/-]+$ ]]; then
  echo "URL_PREFIX must start with / (got: $URL_PREFIX)" >&2; exit 1
fi

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

if [[ $EUID -eq 0 ]]; then
  QUADLET_DIR=/etc/containers/systemd
  CONF_DIR=/etc/seatsurfing
  SYSTEMCTL=(systemctl)
  USERNS=""
else
  QUADLET_DIR="$HOME/.config/containers/systemd"
  CONF_DIR="$HOME/.config/seatsurfing"
  SYSTEMCTL=(systemctl --user)
  # Map the host user to the image's uid 65532 so the container can read the 0600 secrets.
  USERNS="UserNS=keep-id:uid=65532,gid=65532"
fi
mkdir -p "$QUADLET_DIR" "$CONF_DIR"
chmod 700 "$CONF_DIR"

echo "==> Building $IMAGE (URL_PREFIX='${URL_PREFIX}')"
podman build --format docker \
  --build-arg URL_PREFIX="$URL_PREFIX" \
  --build-arg CI_VERSION="$(tr -d '[:space:]' < "$REPO/version.txt")" \
  -t "$IMAGE" "$REPO"

# Secrets are generated once and kept on re-runs: changing CRYPT_KEY makes stored
# encrypted data unreadable, changing the JWT key logs everyone out.
if [[ ! -s "$CONF_DIR/jwt-private.pem" || ! -s "$CONF_DIR/jwt-public.pem" ]]; then
  echo "==> Generating JWT key pair"
  # Server needs PKCS#1: OpenSSL 3 requires -traditional, OpenSSL 1.1 rejects it but emits PKCS#1 anyway.
  openssl genrsa -traditional -out "$CONF_DIR/jwt-private.pem" 4096 2>/dev/null \
    || openssl genrsa -out "$CONF_DIR/jwt-private.pem" 4096
  openssl rsa -in "$CONF_DIR/jwt-private.pem" -pubout -out "$CONF_DIR/jwt-public.pem"
  grep -q "BEGIN RSA PRIVATE KEY" "$CONF_DIR/jwt-private.pem" \
    || { echo "JWT private key is not PKCS#1 (BEGIN RSA PRIVATE KEY)" >&2; exit 1; }
fi
if [[ ! -f "$CONF_DIR/crypt.key" ]]; then
  openssl rand -hex 16 > "$CONF_DIR/crypt.key" # 32 characters
fi
if [[ $EUID -eq 0 ]]; then
  chown 65532:65532 "$CONF_DIR"/jwt-*.pem
fi
chmod 600 "$CONF_DIR"/jwt-*.pem "$CONF_DIR/crypt.key"

echo "==> Writing $CONF_DIR/seatsurfing.env"
umask 077
cat > "$CONF_DIR/seatsurfing.env" <<EOF
POSTGRES_URL=$POSTGRES_URL
CRYPT_KEY=$(cat "$CONF_DIR/crypt.key")
JWT_PRIVATE_KEY=/secrets/jwt-private.pem
JWT_PUBLIC_KEY=/secrets/jwt-public.pem
URL_PREFIX=$URL_PREFIX
PUBLIC_SCHEME=$PUBLIC_SCHEME
PUBLIC_PORT=$PUBLIC_PORT
INIT_ORG_DOMAIN=$PUBLIC_DOMAIN
EOF
# Keep any extra settings (SMTP_*, FEATURE_FLAGS, ...) in seatsurfing.local.env.
touch "$CONF_DIR/seatsurfing.local.env"

echo "==> Writing $QUADLET_DIR/$NAME.container"
cat > "$QUADLET_DIR/$NAME.container" <<EOF
[Unit]
Description=Seatsurfing desk booking
Wants=network-online.target
After=network-online.target

[Container]
ContainerName=$NAME
Image=$IMAGE
PublishPort=$PUBLISH:8080
EnvironmentFile=$CONF_DIR/seatsurfing.env
EnvironmentFile=$CONF_DIR/seatsurfing.local.env
Volume=$CONF_DIR/jwt-private.pem:/secrets/jwt-private.pem:ro,Z
Volume=$CONF_DIR/jwt-public.pem:/secrets/jwt-public.pem:ro,Z
$USERNS
HealthCmd=/app/healthcheck
HealthInterval=30s
HealthStartPeriod=20s
NoNewPrivileges=true
DropCapability=ALL

[Service]
Restart=always
TimeoutStartSec=120

[Install]
WantedBy=default.target
EOF

"${SYSTEMCTL[@]}" daemon-reload
"${SYSTEMCTL[@]}" restart "$NAME.service"
if [[ $EUID -ne 0 ]] && ! loginctl show-user "$USER" -p Linger 2>/dev/null | grep -q yes; then
  echo "Note: run 'sudo loginctl enable-linger $USER' so the service starts at boot without a login."
fi

echo "==> Done. Status: ${SYSTEMCTL[*]} status $NAME   Logs: journalctl ${SYSTEMCTL[1]:-} -u $NAME -f"
echo "    URL: $PUBLIC_SCHEME://$PUBLIC_DOMAIN${URL_PREFIX}/ui/"
if [[ ! -s "$CONF_DIR/seatsurfing.local.env" ]]; then
  echo "    First login: admin@$PUBLIC_DOMAIN / Sea!surf1ng - change it, or set INIT_ORG_USER/INIT_ORG_PASS"
  echo "    in $CONF_DIR/seatsurfing.local.env before the first start."
fi

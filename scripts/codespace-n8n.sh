#!/usr/bin/env bash
# Starts the LendLoop n8n inside a GitHub Codespace (postStartCommand in
# .devcontainer/devcontainer.json). Secrets are Codespaces secrets, which the
# codespace exposes as env vars; they are passed to Docker by name (-e NAME),
# so no value appears on a command line or in a log.
set -euo pipefail
cd "$(dirname "$0")/.."

names=(N8N_ENCRYPTION_KEY N8N_INSTANCE_OWNER_EMAIL N8N_INSTANCE_OWNER_PASSWORD_HASH
  N8N_WEBHOOK_AUTH_TOKEN LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET
  CONVEX_HTTP_URL DB_POSTGRESDB_HOST DB_POSTGRESDB_DATABASE DB_POSTGRESDB_USER
  DB_POSTGRESDB_PASSWORD)
missing=()
for n in "${names[@]}"; do [ -n "${!n:-}" ] || missing+=("$n"); done
if [ ${#missing[@]} -gt 0 ]; then
  echo "Missing Codespaces secrets: ${missing[*]} (see docs/DEPLOY.md). n8n not started." >&2
  exit 0 # don't fail the codespace itself
fi

# Public URL of the forwarded port, e.g. https://<codespace>-5678.app.github.dev
export N8N_WEBHOOK_URL="https://${CODESPACE_NAME}-5678.${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN}/"

for _ in $(seq 1 60); do docker info >/dev/null 2>&1 && break; sleep 2; done

ctx=$(mktemp -d); trap 'rm -rf "$ctx"' EXIT
cp deploy/n8n/Dockerfile deploy/n8n/start.sh "$ctx/"
cp -r n8n/workflows "$ctx/workflows"
docker build -q -t lendloop-n8n:codespace "$ctx" >/dev/null

env_args=()
for n in "${names[@]}" N8N_WEBHOOK_URL; do env_args+=(-e "$n"); done
docker rm -f lendloop-n8n >/dev/null 2>&1 || true
docker run -d --name lendloop-n8n --restart unless-stopped -p 5678:5678 \
  "${env_args[@]}" -e LENDLOOP_IMPORT_ON_BOOT=true -e N8N_LISTEN_ADDRESS=0.0.0.0 \
  lendloop-n8n:codespace >/dev/null

# The webhook must be reachable without a GitHub login.
gh codespace ports visibility 5678:public -c "$CODESPACE_NAME" >/dev/null 2>&1 \
  || echo "Set port 5678 to Public in the Ports tab (right-click > Port Visibility)."
echo "n8n starting at $N8N_WEBHOOK_URL (about 2 minutes; docker logs -f lendloop-n8n)"

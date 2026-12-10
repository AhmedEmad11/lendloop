#!/bin/sh
# Boot script for the hosted n8n container (see Dockerfile).
# 1. checks required secrets are present (names only, never values)
# 2. if LENDLOOP_IMPORT_ON_BOOT=true: imports the header-auth credential from
#    N8N_WEBHOOK_AUTH_TOKEN and imports + publishes the workflows in the image
# 3. execs n8n
# Import is off in the hosted image: on 0.25 vCPU each `n8n import`/`publish`
# boots a full n8n, which kept the port closed ~8 min and failed the platform
# health check. scripts/n8n-sync-remote.sh runs the same import from a dev
# machine against the remote database instead.
set -eu

missing=""
for name in N8N_ENCRYPTION_KEY N8N_INSTANCE_OWNER_EMAIL N8N_INSTANCE_OWNER_PASSWORD_HASH \
  N8N_WEBHOOK_AUTH_TOKEN LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET \
  CONVEX_HTTP_URL \
  DB_POSTGRESDB_HOST DB_POSTGRESDB_DATABASE DB_POSTGRESDB_USER DB_POSTGRESDB_PASSWORD; do
  eval "value=\${$name:-}"
  [ -n "$value" ] || missing="$missing $name"
done
if [ -n "$missing" ]; then
  echo "Missing env vars:$missing" >&2
  echo "See docs/DEPLOY.md in the LendLoop repo." >&2
  exit 1
fi
# Optional: the public base URL, so the editor shows correct webhook URLs.
if [ -n "${N8N_WEBHOOK_URL:-}" ]; then
  export N8N_EDITOR_BASE_URL="${N8N_EDITOR_BASE_URL:-$N8N_WEBHOOK_URL}"
fi

if [ "${LENDLOOP_IMPORT_ON_BOOT:-false}" = "true" ]; then
  echo "Importing LendLoop credential..."
  old_umask=$(umask)
  umask 077
  cred=$(mktemp)
  printf '[{"id":"lendloopHdrAuth1","name":"LendLoop webhook header","type":"httpHeaderAuth","data":{"name":"X-LendLoop-Auth","value":"%s"}}]' \
    "$N8N_WEBHOOK_AUTH_TOKEN" > "$cred"
  n8n import:credentials --input="$cred" || { rm -f "$cred"; exit 1; }
  rm -f "$cred"
  umask "$old_umask"

  echo "Importing and publishing workflows..."
  n8n import:workflow --separate --input=/workflows
  for id in lendloopErrorWf1 lendloopNotifyWf lendloopRemindWf; do
    n8n publish:workflow --id="$id"
  done

fi

if [ "${LENDLOOP_IMPORT_ONLY:-false}" = "true" ]; then
  echo "Import done (LENDLOOP_IMPORT_ONLY=true); not starting n8n."
  exit 0
fi

echo "Starting n8n..."
exec n8n start

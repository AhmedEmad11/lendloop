#!/bin/sh
# Boot script for the n8n Hugging Face Space (see Dockerfile).
# 1. checks required secrets are present (names only, never values)
# 2. imports the header-auth credential from N8N_WEBHOOK_AUTH_TOKEN
# 3. imports + publishes the workflows shipped in the image
# 4. execs n8n
# The repo is the source of truth: edits made in the n8n editor are replaced
# on the next restart.
set -eu

# Hugging Face sets SPACE_HOST (e.g. user-lendloop-n8n.hf.space); n8n needs its public URL.
if [ -z "${N8N_WEBHOOK_URL:-}" ] && [ -n "${SPACE_HOST:-}" ]; then
  export N8N_WEBHOOK_URL="https://$SPACE_HOST/"
fi

missing=""
for name in N8N_ENCRYPTION_KEY N8N_INSTANCE_OWNER_EMAIL N8N_INSTANCE_OWNER_PASSWORD_HASH \
  N8N_WEBHOOK_AUTH_TOKEN LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET \
  CONVEX_HTTP_URL N8N_WEBHOOK_URL \
  DB_POSTGRESDB_HOST DB_POSTGRESDB_DATABASE DB_POSTGRESDB_USER DB_POSTGRESDB_PASSWORD; do
  eval "value=\${$name:-}"
  [ -n "$value" ] || missing="$missing $name"
done
if [ -n "$missing" ]; then
  echo "Missing Space secrets/variables:$missing" >&2
  echo "See docs/DEPLOY.md in the LendLoop repo." >&2
  exit 1
fi
export N8N_EDITOR_BASE_URL="${N8N_EDITOR_BASE_URL:-$N8N_WEBHOOK_URL}"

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

echo "Starting n8n..."
exec n8n start

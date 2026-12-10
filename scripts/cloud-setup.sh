#!/usr/bin/env bash
# Prepares the free-tier live demo (Vercel + Convex Cloud + n8n on a Hugging Face
# Space + Neon Postgres). Safe to re-run. See docs/DEPLOY.md.
#
#   1. creates .env.cloud (gitignored, chmod 600) with fresh secrets for the demo;
#      they are separate from the local .env ones
#   2. asks once for the n8n owner email + password and stores only a bcrypt hash
#   3. sets the Convex Cloud env vars and deploys the functions
#      (needs CONVEX_DEPLOY_KEY and HF_SPACE in .env.cloud)
#   4. lists which Space secrets and Vercel env vars to paste (names only)
#
# Secret values are never printed. Copy them from .env.cloud into each dashboard.
set -euo pipefail
cd "$(dirname "$0")/.."

N8N_IMAGE=docker.n8n.io/n8nio/n8n:2.48.6
CLOUD=.env.cloud
touch "$CLOUD" && chmod 600 "$CLOUD"

has() { grep -qE "^$1=.+" "$2"; }
get() { grep -E "^$1=" "$2" | tail -1 | cut -d= -f2- | tr -d '\r"'; }
put() { # put NAME VALUE: replace or append in .env.cloud
  sed -i "/^$1=/d" "$CLOUD"
  [ -s "$CLOUD" ] && [ -n "$(tail -c1 "$CLOUD")" ] && echo >> "$CLOUD"
  printf '%s=%s\n' "$1" "$2" >> "$CLOUD"
}

has NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY .env || { echo "Add the Clerk keys to .env first (README > Clerk)." >&2; exit 1; }

for key in LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET N8N_WEBHOOK_AUTH_TOKEN N8N_ENCRYPTION_KEY; do
  if ! has "$key" "$CLOUD"; then put "$key" "$(openssl rand -hex 32)"; echo "generated $key"; fi
done

if ! has N8N_INSTANCE_OWNER_PASSWORD_HASH "$CLOUD"; then
  read -rp "n8n owner email (your login for the n8n editor): " owner
  read -rsp "n8n owner password (8+ chars, 1 number, 1 capital): " pw; echo
  hash=$(printf %s "$pw" | docker run --rm -i --entrypoint node "$N8N_IMAGE" -e \
    'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(require("/usr/local/lib/node_modules/n8n/node_modules/bcryptjs").hashSync(s,10)))')
  unset pw
  put N8N_INSTANCE_OWNER_EMAIL "$owner"
  put N8N_INSTANCE_OWNER_PASSWORD_HASH "$hash"
  echo "stored bcrypt hash of the n8n owner password (the password itself is not saved)"
fi

for key in CONVEX_DEPLOY_KEY HF_SPACE; do
  if ! has "$key" "$CLOUD"; then
    echo
    echo "Next: add $key to $CLOUD, then re-run this script."
    echo "  CONVEX_DEPLOY_KEY  Convex dashboard > your project > Production > Settings > Deploy key"
    echo "  HF_SPACE           your Space id, e.g. your-hf-name/lendloop-n8n"
    exit 0
  fi
done

deploy_key=$(get CONVEX_DEPLOY_KEY "$CLOUD")
deployment=${deploy_key#*:}; deployment=${deployment%%|*}
space=$(get HF_SPACE "$CLOUD")
# HF subdomain: "<owner>-<name>.hf.space", lowercased, with "_" and "." turned into "-".
space_host="$(echo "${space/\//-}" | tr 'A-Z_.' 'a-z--').hf.space"
convex_site="https://$deployment.convex.site"
put CONVEX_HTTP_URL "$convex_site"

pk=$(get NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY .env)
issuer="https://$(echo "${pk#pk_*_}" | base64 -d 2>/dev/null | tr -d '$')"

echo "Setting Convex Cloud env vars on $deployment..."
envfile=$(mktemp); trap 'rm -f "$envfile"' EXIT; chmod 600 "$envfile"
{
  echo "CLERK_JWT_ISSUER_DOMAIN=$issuer"
  echo "N8N_WEBHOOK_URL=https://$space_host/webhook"
  for key in LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET N8N_WEBHOOK_AUTH_TOKEN; do
    echo "$key=$(get "$key" "$CLOUD")"
  done
  if has ADMIN_EMAILS .env; then echo "ADMIN_EMAILS=$(get ADMIN_EMAILS .env)"; fi
} > "$envfile"
CONVEX_DEPLOY_KEY="$deploy_key" npx convex env set --force --from-file "$envfile" >/dev/null

echo "Deploying Convex functions..."
CONVEX_DEPLOY_KEY="$deploy_key" npx convex deploy

cat <<EOF

Done. Convex Cloud is configured. Values are in $CLOUD; nothing was printed.

Hugging Face Space ($space) > Settings > Variables and secrets.
Add each as a *Secret*, copying the value from $CLOUD:
  N8N_ENCRYPTION_KEY  N8N_INSTANCE_OWNER_EMAIL  N8N_INSTANCE_OWNER_PASSWORD_HASH
  N8N_WEBHOOK_AUTH_TOKEN  LENDLOOP_N8N_HMAC_SECRET  LENDLOOP_CONVEX_HMAC_SECRET
  CONVEX_HTTP_URL (= $convex_site)
plus the Neon connection, from Neon > Connect (direct connection, not pooled):
  DB_POSTGRESDB_HOST  DB_POSTGRESDB_DATABASE  DB_POSTGRESDB_USER  DB_POSTGRESDB_PASSWORD
Then push the Space:  ./scripts/hf-space-push.sh

Vercel > Project > Settings > Environment Variables:
  NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY  CLERK_SECRET_KEY  (from .env)
  CONVEX_DEPLOY_KEY                  (from $CLOUD)
EOF

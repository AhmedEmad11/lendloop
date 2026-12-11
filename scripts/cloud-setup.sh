#!/usr/bin/env bash
# Prepares the free-tier live demo (Vercel + Convex Cloud + n8n in a Codespace +
# Neon Postgres). Safe to re-run; each step runs once its inputs exist.
# See docs/DEPLOY.md.
#
#   1. creates .env.cloud (gitignored, chmod 600) with fresh secrets for the demo;
#      they are separate from the local .env ones
#   2. asks once for the n8n owner email + password and stores only a bcrypt hash
#   3. writes .env.n8n (gitignored, chmod 600): the n8n container env, which
#      scripts/codespace-secrets.sh uploads as Codespaces secrets
#   4. with CONVEX_DEPLOY_KEY: sets the Convex Cloud env vars and deploys functions
#
# Secret values are never printed.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"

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

# --- 1. generated secrets ---------------------------------------------------
for key in LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET N8N_WEBHOOK_AUTH_TOKEN N8N_ENCRYPTION_KEY; do
  if ! has "$key" "$CLOUD"; then put "$key" "$(openssl rand -hex 32)"; echo "generated $key"; fi
done

# --- 2. n8n owner -----------------------------------------------------------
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

# Derived URLs (once their inputs exist).
if has CONVEX_DEPLOY_KEY "$CLOUD"; then
  deploy_key=$(get CONVEX_DEPLOY_KEY "$CLOUD")
  deployment=${deploy_key#*:}; deployment=${deployment%%|*}
  put CONVEX_HTTP_URL "https://$deployment.convex.site"
fi
# Public n8n URL (the codespace's forwarded port 5678). Unknown until the
# codespace exists; Convex's N8N_WEBHOOK_URL is set once it is in .env.cloud.
n8n_url=$(get N8N_PUBLIC_URL "$CLOUD" 2>/dev/null || true)
n8n_url=${n8n_url%/}

CONTAINER_ENV="N8N_ENCRYPTION_KEY N8N_INSTANCE_OWNER_EMAIL N8N_INSTANCE_OWNER_PASSWORD_HASH
  N8N_WEBHOOK_AUTH_TOKEN LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET CONVEX_HTTP_URL
  DB_POSTGRESDB_HOST DB_POSTGRESDB_DATABASE DB_POSTGRESDB_USER DB_POSTGRESDB_PASSWORD"

# --- 3. n8n container env ---------------------------------------------------
out=.env.n8n
: > "$out"; chmod 600 "$out"
missing=""
for key in $CONTAINER_ENV; do
  if has "$key" "$CLOUD"; then echo "$key=$(get "$key" "$CLOUD")" >> "$out"; else missing="$missing $key"; fi
done
echo "wrote $out (n8n container env, values not shown)"
[ -z "$missing" ] || echo "  still missing:$missing"

# --- 4. Convex Cloud --------------------------------------------------------
if [ -n "${deploy_key:-}" ]; then
  pk=$(get NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY .env)
  issuer="https://$(echo "${pk#pk_*_}" | base64 -d 2>/dev/null | tr -d '$')"
  echo "Setting Convex Cloud env vars on $deployment..."
  envfile=$(mktemp); chmod 600 "$envfile"
  {
    echo "CLERK_JWT_ISSUER_DOMAIN=$issuer"
    [ -z "$n8n_url" ] || echo "N8N_WEBHOOK_URL=$n8n_url/webhook"
    for key in LENDLOOP_N8N_HMAC_SECRET LENDLOOP_CONVEX_HMAC_SECRET N8N_WEBHOOK_AUTH_TOKEN; do
      echo "$key=$(get "$key" "$CLOUD")"
    done
    if has ADMIN_EMAILS .env; then echo "ADMIN_EMAILS=$(get ADMIN_EMAILS .env)"; fi
  } > "$envfile"
  CONVEX_DEPLOY_KEY="$deploy_key" npx convex env set --force --from-file "$envfile" >/dev/null
  rm -f "$envfile"
  echo "Deploying Convex functions..."
  CONVEX_DEPLOY_KEY="$deploy_key" npx convex deploy
fi

# --- what's left ------------------------------------------------------------
echo
has DB_POSTGRESDB_HOST "$CLOUD" || echo "- Add DB_POSTGRESDB_HOST/_DATABASE/_USER/_PASSWORD from Neon > Connect (pooling off) to $CLOUD."
has CONVEX_DEPLOY_KEY "$CLOUD" || echo "- Add CONVEX_DEPLOY_KEY (Convex dashboard > Production > Settings > Deploy key) to $CLOUD."
echo "- Re-run this script after adding any of the above."
echo "- Upload the n8n env as Codespaces secrets: ./scripts/codespace-secrets.sh, then create the codespace."
[ -n "$n8n_url" ] || echo "- Once the codespace runs, add N8N_PUBLIC_URL=https://<codespace>-5678.app.github.dev to $CLOUD and re-run."
echo "- Vercel env: NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY, CLERK_SECRET_KEY (from .env), CONVEX_DEPLOY_KEY (from $CLOUD)."

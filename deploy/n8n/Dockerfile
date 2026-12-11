# n8n for the LendLoop live demo on a container host (GitHub Codespaces;
# see .devcontainer/ and docs/DEPLOY.md).
# Same image and flags as docker-compose.yml. Differences:
#   - listens on 5678 behind the host's HTTPS proxy
#   - stores data in external Postgres (the container disk is wiped on redeploy)
#   - the owner account comes from env, so nobody can claim a fresh public instance
#   - start.sh imports the credential + workflows from the repo on every boot
# Secrets (HMAC keys, webhook token, DB password, encryption key, owner hash)
# are container env vars, never baked into the image. See docs/DEPLOY.md.
FROM docker.io/n8nio/n8n:2.48.6

ENV N8N_PORT=5678 \
    N8N_PROTOCOL=https \
    N8N_PROXY_HOPS=1 \
    GENERIC_TIMEZONE=UTC \
    TZ=UTC \
    DB_TYPE=postgresdb \
    DB_POSTGRESDB_PORT=5432 \
    DB_POSTGRESDB_SSL_ENABLED=true \
    # n8n's default pool (2 connections, 20 s wait) starved on a remote database
    # (Neon, cross-region): startup tasks timed out and webhooks never registered.
    DB_POSTGRESDB_POOL_SIZE=8 \
    DB_POSTGRESDB_CONNECTION_TIMEOUT=60000 \
    N8N_INSTANCE_OWNER_MANAGED_BY_ENV=true \
    N8N_BLOCK_ENV_ACCESS_IN_NODE=false \
    NODE_FUNCTION_ALLOW_BUILTIN=crypto \
    CODE_ENABLE_STDOUT=true \
    LENDLOOP_FORCE_FAIL=false \
    EXECUTIONS_DATA_SAVE_ON_SUCCESS=none \
    EXECUTIONS_DATA_PRUNE=true \
    EXECUTIONS_DATA_MAX_AGE=168 \
    N8N_DIAGNOSTICS_ENABLED=false \
    N8N_PERSONALIZATION_ENABLED=false \
    N8N_VERSION_NOTIFICATIONS_ENABLED=false \
    # Fit a 512 MB free container (measured: ~360 MB steady, ~480 MB peak on first
    # boot). Node's default heap cap (~half the cgroup) crashed n8n under load, so
    # raise it; shrink the Code-node runner; drop optional modules LendLoop doesn't use.
    NODE_OPTIONS=--max-old-space-size=352 \
    N8N_RUNNERS_MAX_OLD_SPACE_SIZE=96 \
    N8N_RUNNERS_MAX_CONCURRENCY=2 \
    N8N_DISABLED_MODULES=insights,community-packages,data-table,mcp,mcp-discovery,mcp-registry,chat-hub,workflow-builder,quick-connect,inbox,promotions,skills,instance-ai,knowledge,agents,agent-evals,otel,sso-oidc,sso-saml,ldap,log-streaming,source-control,breaking-changes,provisioning,external-secrets

COPY --chown=node:node workflows /workflows
COPY --chown=node:node start.sh /start.sh

EXPOSE 5678
ENTRYPOINT ["tini", "-s", "--", "/bin/sh", "/start.sh"]

# n8n for the LendLoop live demo on a Hugging Face Docker Space.
# Same image and flags as docker-compose.yml. Differences:
#   - listens on 7860 (the Space's app_port) behind HF's HTTPS proxy
#   - stores data in external Postgres (the Space disk is wiped on restart)
#   - the owner account comes from env, so nobody can claim a fresh public instance
#   - start.sh imports the credential + workflows from the repo on every boot
# Secrets (HMAC keys, webhook token, DB password, encryption key, owner hash)
# are Space secrets, never baked into the image. See docs/DEPLOY.md.
FROM docker.n8n.io/n8nio/n8n:2.48.6

ENV N8N_PORT=7860 \
    N8N_PROTOCOL=https \
    N8N_PROXY_HOPS=1 \
    GENERIC_TIMEZONE=UTC \
    TZ=UTC \
    DB_TYPE=postgresdb \
    DB_POSTGRESDB_PORT=5432 \
    DB_POSTGRESDB_SSL_ENABLED=true \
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
    N8N_VERSION_NOTIFICATIONS_ENABLED=false

COPY --chown=node:node workflows /workflows
COPY --chown=node:node start.sh /start.sh

EXPOSE 7860
ENTRYPOINT ["tini", "--", "/bin/sh", "/start.sh"]

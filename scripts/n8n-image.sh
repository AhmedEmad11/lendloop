#!/usr/bin/env bash
# Builds the hosted n8n image (deploy/n8n + n8n/workflows) for linux/arm64,
# the architecture SnapDeploy runs, and saves it as a gzipped docker-save file
# to upload with SnapDeploy's "deploy image" (dashboard or MCP connector).
# The image holds no secrets: they are container env vars (scripts/cloud-setup.sh).
#
#   ./scripts/n8n-image.sh [output.tar.gz]    default: ./lendloop-n8n.tar.gz
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-lendloop-n8n.tar.gz}

# Same guard as AGENTS.md rule 4: the exported workflows must not carry secrets.
if git grep -nIE '[0-9a-f]{64}|sk_(test|live)_|"value":\s*"[^"=$]{12,}"' -- n8n/workflows deploy/n8n; then
  echo "Possible secret in the files above; refusing to build." >&2; exit 1
fi

ctx=$(mktemp -d); trap 'rm -rf "$ctx"' EXIT
cp deploy/n8n/Dockerfile deploy/n8n/start.sh "$ctx/"
cp -r n8n/workflows "$ctx/workflows"
# No RUN steps, so no emulation is needed to build for arm64 on an amd64 machine.
docker buildx build --platform linux/arm64 -t lendloop-n8n:arm64 --load "$ctx"
docker save lendloop-n8n:arm64 | gzip -1 > "$out"
echo "Saved $out ($(du -h "$out" | cut -f1)). Upload it as image for container lendloop-n8n, port 5678."

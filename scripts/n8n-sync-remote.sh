#!/usr/bin/env bash
# Imports the LendLoop credential and workflows into the hosted n8n's database
# (Neon), running the n8n CLI on this machine instead of in the 0.25 vCPU
# container. Run it once after setting up the database, and again whenever
# n8n/workflows/ changes. A running hosted n8n picks the published versions up
# by itself ("A running n8n applies this change shortly").
#
# Reads the container env from .env.snapdeploy (written by scripts/cloud-setup.sh);
# values are passed to Docker via --env-file and never printed.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -s .env.snapdeploy ] || { echo "Run ./scripts/cloud-setup.sh first (.env.snapdeploy missing)." >&2; exit 1; }

if git grep -nIE '[0-9a-f]{64}|sk_(test|live)_|"value":\s*"[^"=$]{12,}"' -- n8n/workflows deploy/n8n; then
  echo "Possible secret in the files above; refusing to import." >&2; exit 1
fi

ctx=$(mktemp -d); trap 'rm -rf "$ctx"' EXIT
cp deploy/n8n/Dockerfile deploy/n8n/start.sh "$ctx/"
cp -r n8n/workflows "$ctx/workflows"
docker build -q -t lendloop-n8n:local "$ctx" >/dev/null

docker run --rm --env-file .env.snapdeploy \
  -e LENDLOOP_IMPORT_ON_BOOT=true -e LENDLOOP_IMPORT_ONLY=true \
  lendloop-n8n:local 2>&1 | grep -E 'Missing|Importing|imported|Publishing|Import done|rror' || true

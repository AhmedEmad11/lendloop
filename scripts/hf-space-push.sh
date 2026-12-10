#!/usr/bin/env bash
# Builds the Hugging Face Space contents (deploy/hf-n8n + n8n/workflows) and
# pushes them to the Space repo named by HF_SPACE in .env.cloud.
# Git asks for your HF username and an access token with write access
# (huggingface.co > Settings > Access Tokens). No secrets are pushed: the
# workflow JSON holds none (checked below), and runtime secrets are Space secrets.
set -euo pipefail
cd "$(dirname "$0")/.."

space=$(grep -E '^HF_SPACE=' .env.cloud 2>/dev/null | tail -1 | cut -d= -f2- | tr -d '\r"' || true)
[ -n "$space" ] || { echo "Set HF_SPACE=<user>/<space> in .env.cloud (see docs/DEPLOY.md)." >&2; exit 1; }

# Same guard as AGENTS.md rule 4: the exported workflows must not carry secrets.
if git grep -nIE '[0-9a-f]{64}|sk_(test|live)_|"value":\s*"[^"=$]{12,}"' -- n8n/workflows deploy/hf-n8n; then
  echo "Possible secret in the files above; refusing to push." >&2; exit 1
fi

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
git clone --depth 1 "https://huggingface.co/spaces/$space" "$work/space"
find "$work/space" -mindepth 1 -maxdepth 1 ! -name .git ! -name .gitattributes -exec rm -rf {} +
cp deploy/hf-n8n/Dockerfile deploy/hf-n8n/start.sh deploy/hf-n8n/README.md "$work/space/"
cp -r n8n/workflows "$work/space/workflows"

cd "$work/space"
git add -A
if git diff --cached --quiet; then echo "Space is already up to date."; exit 0; fi
git -c user.name="LendLoop deploy" -c user.email="deploy@lendloop.invalid" \
  commit -qm "Sync from LendLoop $(git -C "$OLDPWD" rev-parse --short HEAD)"
git push origin HEAD
echo "Pushed. The Space rebuilds now: https://huggingface.co/spaces/$space (Logs tab shows progress)."

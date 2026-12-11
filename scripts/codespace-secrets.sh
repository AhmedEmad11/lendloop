#!/usr/bin/env bash
# Uploads the n8n container env (.env.n8n, from scripts/cloud-setup.sh) as
# GitHub Codespaces user secrets visible only to this repository's codespaces.
# gh reads the values from the file; nothing is printed. Needs the gh
# "codespace" scope: gh auth refresh -h github.com -s codespace
set -euo pipefail
cd "$(dirname "$0")/.."
[ -s .env.n8n ] || { echo "Run ./scripts/cloud-setup.sh first (.env.n8n missing)." >&2; exit 1; }
repo=$(gh repo view --json nameWithOwner -q .nameWithOwner)
# One secret at a time through stdin: `gh secret set -f` parses the file as
# dotenv and expands "$", which mangled the bcrypt password hash.
while IFS= read -r line; do
  [ -n "$line" ] || continue
  printf '%s' "${line#*=}" | gh secret set "${line%%=*}" --user --app codespaces --repos "$repo" >/dev/null
done < .env.n8n
echo "Set $(grep -c '=' .env.n8n) Codespaces secrets for $repo (names: $(cut -d= -f1 .env.n8n | tr '\n' ' '))"

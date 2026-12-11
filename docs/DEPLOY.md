# Live demo on free tiers

This guide hosts LendLoop publicly with no credit card. The [README quick start](../README.md#quick-start) (Docker Compose) is still the main way to run a fresh clone; this is an extra live link.

| Piece | Host | Free-tier notes |
|---|---|---|
| Next.js | Vercel (Hobby) | Builds from the GitHub repo. |
| Convex | Convex Cloud (free plan) | Same code. Crons and the scheduler work as they do locally. |
| n8n | GitHub Codespaces (2 cores, 8 GB) | Free personal quota: 120 core-hours a month, so about 60 hours on this machine. It stops when idle, so it covers a review window, not 24/7. n8n keeps its data in Postgres. |
| n8n database | Neon Postgres (free plan) | Compute suspends after 5 min idle and wakes on the next query. |
| Auth | The Clerk development instance you already use | Works on `*.vercel.app` as is. |

Finding a free n8n host took several tries (D32, D39 in the [decision log](DECISIONS.md)):
- Render, Northflank and Koyeb now ask for a card.
- Hugging Face Docker Spaces need a PRO plan (`402 Payment Required`).
- Zeabur no longer accepts new customers.
- SnapDeploy's free container (0.25 vCPU, 512 MB) never finished booting n8n.

```mermaid
flowchart LR
  B[Browser] --> V[Vercel<br/>Next.js]
  B -- JWT --> C[Convex Cloud]
  C -- "POST /webhook/lendloop/request-event<br/>HMAC + header auth" --> S[Codespace<br/>n8n]
  S -- "GET/POST https://&lt;deployment&gt;.convex.site/n8n/*<br/>HMAC" --> C
  S --> N[(Neon Postgres)]
```

The signing scheme, idempotency and retries don't change. Only the URLs do: `N8N_WEBHOOK_URL` and `CONVEX_HTTP_URL` now point at public HTTPS hosts instead of Docker hostnames.

## The n8n image

`deploy/n8n/` is the compose n8n service turned into a standalone image: the same version (2.48.6) and the same flags, with these changes. The codespace builds and runs it (`scripts/codespace-n8n.sh`, run by `.devcontainer/devcontainer.json` on every start).

- **External Postgres.** The container disk doesn't survive redeploys.
- **Owner account from env.** The owner is created from `N8N_INSTANCE_OWNER_*`, where the password is a bcrypt hash. Nobody can claim a fresh public instance through the setup page.
- **Imports on boot.** With `LENDLOOP_IMPORT_ON_BOOT=true` (set by the codespace script), it imports the header-auth credential (from env) and the three workflows (baked into the image), then publishes them. The repo stays the source of truth, so edits made in the editor are replaced on restart. It defaults to off for tiny hosts (D38).
- **Tuned for 512 MB**, from the SnapDeploy attempt. Harmless on the codespace. We measured ~360 MB steady and ~480 MB peak on the first boot, which is when the database migrations run.
  - Node's default heap cap (about half the container) crashed n8n under load, so the image raises it.
  - The Code-node runner gets a smaller heap.
  - Optional modules LendLoop doesn't use (AI, MCP, chat, SSO, insights…) are switched off.
- **Fails loudly on missing config.** If a required env var is missing, the container exits and logs the names only.

## Steps

You need `.env` from the quick start (the Clerk keys, plus `ADMIN_EMAILS` if you want it) and Docker.

1. **Accounts.** Sign up with GitHub or email; none of these asks for a card:
   - <https://dashboard.convex.dev>
   - <https://console.neon.tech>
   - <https://vercel.com>
   - GitHub Codespaces needs nothing extra: personal accounts get a free monthly quota.
2. **Secrets.** Run `./scripts/cloud-setup.sh`.
   - It creates `.env.cloud` (gitignored, mode 600) with new HMAC secrets, a webhook token and an n8n encryption key, all separate from your local ones.
   - It asks once for the n8n owner email and password, and stores only the bcrypt hash.
3. **Neon.** Create a project. Get the **direct** connection string, not the pooled one, because n8n runs migrations and holds its own pool:
   - **CLI:** `npx neon@latest connection-string <branch> --project-id <id>`
   - **Dashboard:** **Connect**, with pooling off

   Put its parts in `.env.cloud`:
   - `DB_POSTGRESDB_HOST`
   - `DB_POSTGRESDB_DATABASE`
   - `DB_POSTGRESDB_USER`
   - `DB_POSTGRESDB_PASSWORD`

   The image raises n8n's DB pool to 8 connections with a 60 s wait. With the default 2 connections and 20 s, startup tasks timed out against a remote database and the webhooks never registered (D37).
4. **Convex Cloud.** Choose **Create project**, then **Production → Settings → Deploy key**. Add the key to `.env.cloud` as `CONVEX_DEPLOY_KEY=prod:...`.
5. **Run `./scripts/cloud-setup.sh` again.** This time it:
   - sets the Convex Cloud env vars: the issuer, both HMAC secrets, the webhook token, `ADMIN_EMAILS`, and, once `N8N_PUBLIC_URL` is known (step 6), `N8N_WEBHOOK_URL=<N8N_PUBLIC_URL>/webhook`;
   - deploys the Convex functions;
   - writes `.env.n8n`, the n8n container env.
6. **Codespace.**
   1. Run `gh auth refresh -h github.com -s codespace` once, then `./scripts/codespace-secrets.sh`. It uploads `.env.n8n` as Codespaces user secrets visible only to this repo's codespaces; gh reads the values from the file and prints names only.
   2. Create the codespace: **Code → Codespaces → Create codespace on main** (or `gh codespace create -R <owner>/lendloop -b main`). On start it builds the image and runs n8n with those secrets. The public URL is `https://<codespace-name>-5678.app.github.dev`.
   3. Make port 5678 **Public** so Convex can reach it without a GitHub login. The script tries `gh codespace ports visibility 5678:public`; if that fails, right-click the port in the **Ports** tab and choose **Port Visibility → Public**.
   4. Add `N8N_PUBLIC_URL=https://<codespace-name>-5678.app.github.dev` to `.env.cloud` and re-run `./scripts/cloud-setup.sh`. This points Convex at the codespace.
   5. Check: `<url>/healthz` returns `{"status":"ok"}` about a minute after start, and a POST to `<url>/webhook/lendloop/request-event` without the header token returns 403.
7. **Vercel.** Import the GitHub repo and set:

   | Setting | Value |
   |---|---|
   | Build command | `npx convex deploy --cmd 'npm run build'` |
   | Env `NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY` | from `.env` |
   | Env `CLERK_SECRET_KEY` | from `.env` |
   | Env `CONVEX_DEPLOY_KEY` | from `.env.cloud` |

   `convex deploy --cmd` pushes the functions and injects `NEXT_PUBLIC_CONVEX_URL` into the build.
8. **Check it end to end.**
   1. Sign in on the Vercel URL. Your email becomes admin if it is in `ADMIN_EMAILS`.
   2. With a second account, request one of your tools.
   3. In the codespace, `docker logs lendloop-n8n` shows `[lendloop] request.created -> y***@...`, and Convex **Data → automationEvents** shows the event as `sent`.
   4. For reminders, open "Overdue reminders" in the n8n editor and choose **Execute workflow**.

## How the free tiers behave

- **Running hours.** The free personal quota is 120 core-hours a month, which is 60 hours on this 2-core machine. A codespace stops after 30 idle minutes by default; idle means no editor or terminal activity, and webhook traffic doesn't count. For a review window, raise the timeout (up to 240 minutes) in **GitHub → Settings → Codespaces → Default idle timeout**, then start the codespace again from **Code → Codespaces**. The URL stays the same as long as the codespace isn't deleted. While it's down:
  - the app keeps working;
  - Convex retries each event 4 times over about 12 minutes, then marks it `failed` with `lastError`, which shows on the loan card and in Admin. This is the designed "nothing fails silently" path.
- **Startup.** The image build and workflow import take about 2 minutes on the first start of a codespace. For a few seconds after `/healthz` turns green, webhooks return 404 while the workflows register. The 30-second Convex retry covers that.
- **Scheduled reminders** (08:00 UTC) run only while the container is up. During a review you can run them by hand as in step 8. If you open the n8n editor in a browser, GitHub may show a one-time notice page for the forwarded port first.
- **Neon** compute resumes on the first query after idling, which adds about a second. The first boot against an empty database runs about 300 migrations, which took about 2 minutes from Europe.

## Rotating or resetting

- **One secret.** Delete its line from `.env.cloud` and re-run `cloud-setup.sh`, which updates Convex and rewrites `.env.n8n`. Then re-run `./scripts/codespace-secrets.sh` and rebuild the codespace (**Codespaces: Rebuild Container**).
- **n8n owner password.** Delete `N8N_INSTANCE_OWNER_PASSWORD_HASH` from `.env.cloud`, then re-run both scripts and rebuild the codespace.
- **Never change `N8N_ENCRYPTION_KEY`** while Neon holds data, because n8n can no longer decrypt the stored credential. To start over, recreate the Neon database, then rebuild the codespace.

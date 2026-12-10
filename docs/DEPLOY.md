# Live demo on free tiers

This guide hosts LendLoop publicly with no credit card. The [README quick start](../README.md#quick-start) (Docker Compose) is still the main way to run a fresh clone; this is an extra live link.

| Piece | Host | Free-tier notes |
|---|---|---|
| Next.js | Vercel (Hobby) | Builds from the GitHub repo. |
| Convex | Convex Cloud (free plan) | Same code. Crons and the scheduler work as they do locally. |
| n8n | SnapDeploy (free container, 512 MB, 0.25 vCPU) | 100 running hours a month, so it covers a review window, not 24/7. The disk is wiped on redeploy, so n8n keeps its data in Postgres. |
| n8n database | Neon Postgres (free plan) | Compute suspends after 5 min idle and wakes on the next query. |
| Auth | The Clerk development instance you already use | Works on `*.vercel.app` as is. |

We tried Render first, but it now asks for a card. Hugging Face was next, but Docker Spaces now need a PRO plan (`402 Payment Required`). See D32 in the [decision log](DECISIONS.md).

```mermaid
flowchart LR
  B[Browser] --> V[Vercel<br/>Next.js]
  B -- JWT --> C[Convex Cloud]
  C -- "POST /webhook/lendloop/request-event<br/>HMAC + header auth" --> S[SnapDeploy<br/>n8n]
  S -- "GET/POST https://&lt;deployment&gt;.convex.site/n8n/*<br/>HMAC" --> C
  S --> N[(Neon Postgres)]
```

The signing scheme, idempotency and retries don't change. Only the URLs do: `N8N_WEBHOOK_URL` and `CONVEX_HTTP_URL` now point at public HTTPS hosts instead of Docker hostnames.

## The n8n image

`deploy/n8n/` is the compose n8n service turned into a standalone image: the same version (2.48.6) and the same flags, with these changes.

- **External Postgres.** The container disk doesn't survive redeploys.
- **Owner account from env.** The owner is created from `N8N_INSTANCE_OWNER_*`, where the password is a bcrypt hash. Nobody can claim a fresh public instance through the setup page.
- **Imports from your machine, not on boot.** `./scripts/n8n-sync-remote.sh` imports the header-auth credential and the three workflows into the hosted n8n's database and publishes them. It runs the n8n CLI on your machine with `.env.snapdeploy`. Run it once after setup and again whenever `n8n/workflows/` changes; a running n8n picks up the new versions by itself. On 0.25 vCPU, each `n8n import`/`publish` boots a full n8n. Doing that on every boot kept the port closed for about 8 minutes, and SnapDeploy failed the deploy with `PORT_NOT_RESPONDING` (D38). With no import, the port answers in about 37 s and webhooks register in about 75 s. `LENDLOOP_IMPORT_ON_BOOT=true` brings boot-time import back for hosts with more CPU.
- **Tuned for 512 MB.** We measured ~360 MB steady and ~480 MB peak on the first boot, which is when the database migrations run.
  - Node's default heap cap (about half the container) crashed n8n under load, so the image raises it.
  - The Code-node runner gets a smaller heap.
  - Optional modules LendLoop doesn't use (AI, MCP, chat, SSO, insights…) are switched off.
- **Fails loudly on missing config.** If a required env var is missing, the container exits and logs the names only.

`./scripts/n8n-image.sh` builds it for linux/arm64 (SnapDeploy's architecture) and saves `lendloop-n8n.tar.gz` for upload.

## Steps

You need `.env` from the quick start (the Clerk keys, plus `ADMIN_EMAILS` if you want it) and Docker.

1. **Accounts.** Sign up with GitHub or email; none of these asks for a card:
   - <https://dashboard.convex.dev>
   - <https://console.neon.tech>
   - <https://snapdeploy.dev>
   - <https://vercel.com>
2. **Secrets.** Run `./scripts/cloud-setup.sh`.
   - It creates `.env.cloud` (gitignored, mode 600) with new HMAC secrets, a webhook token and an n8n encryption key, all separate from your local ones.
   - It asks once for the n8n owner email and password, and stores only the bcrypt hash.
3. **Neon.** Create a project (us-east-1 is closest to SnapDeploy). Get the **direct** connection string, not the pooled one, because n8n runs migrations and holds its own pool:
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
   - sets the Convex Cloud env vars: the issuer, both HMAC secrets, the webhook token, `ADMIN_EMAILS`, and `N8N_WEBHOOK_URL=https://lendloop-n8n.containers.snapdeploy.app/webhook`;
   - deploys the Convex functions;
   - writes `.env.snapdeploy`, the n8n container env.

   If your container has another URL, set `N8N_PUBLIC_URL=https://...` in `.env.cloud` first.
6. **SnapDeploy.**
   - Run `./scripts/n8n-sync-remote.sh` to import the credential and workflows into Neon (about 2 minutes).
   - Run `./scripts/n8n-image.sh`.
   - Upload `lendloop-n8n.tar.gz` with **Deploy Your Application → Docker image upload**: name `lendloop-n8n`, port `5678`, size small. To replace an image you must delete the container first: re-uploading to an existing name returns 409. The URL stays the same.
   - Open **Environment** and paste the contents of `.env.snapdeploy`, then restart.
   - The logs show `Owner was set up successfully`, and `https://lendloop-n8n.containers.snapdeploy.app/healthz` returns `{"status":"ok"}` about a minute after start.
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
   3. The SnapDeploy logs show `[lendloop] request.created -> y***@...`, and Convex **Data → automationEvents** shows the event as `sent`.
   4. For reminders, open "Overdue reminders" in the n8n editor and choose **Execute workflow**.

## How the free tiers behave

- **Running hours.** SnapDeploy's free plan has 100 running hours a month. Stop the container between review windows. While it's down:
  - the app keeps working;
  - Convex retries each event 4 times over about 12 minutes, then marks it `failed` with `lastError`, which shows on the loan card and in Admin. This is the designed "nothing fails silently" path.
- **Startup.** For a few seconds after `/healthz` turns green, webhooks return 404 while the workflows register. The 30-second Convex retry covers that.
- **Scheduled reminders** (08:00 UTC) run only while the container is up. During a review you can run them by hand as in step 8.
- **Neon** compute resumes on the first query after idling, which adds about a second. The first boot against an empty database runs about 300 migrations, which took about 2 minutes from Europe.

## Rotating or resetting

- **One secret.** Delete its line from `.env.cloud` and re-run `cloud-setup.sh`, which updates Convex and rewrites `.env.snapdeploy`. Then re-paste the SnapDeploy env.
- **n8n owner password.** Delete `N8N_INSTANCE_OWNER_PASSWORD_HASH` from `.env.cloud`, then re-run the script and re-paste.
- **Never change `N8N_ENCRYPTION_KEY`** while Neon holds data, because n8n can no longer decrypt the stored credential. To start over, recreate the Neon database, then restart the container.

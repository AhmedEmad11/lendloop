# Live demo on free tiers

This guide hosts LendLoop publicly with no credit card. The [README quick start](../README.md#quick-start) (Docker Compose) is still the main way to run a fresh clone; this is an extra live link.

| Piece | Host | Free-tier notes |
|---|---|---|
| Next.js | Vercel (Hobby) | Builds from the GitHub repo. |
| Convex | Convex Cloud (free plan) | Same code. Crons and the scheduler work as they do locally. |
| n8n | Hugging Face Space (Docker, CPU basic) | Sleeps after 48 h without traffic. The disk is wiped on restart, so n8n keeps its data in Postgres. |
| n8n database | Neon Postgres (free plan) | Compute suspends after 5 min idle and wakes on the next query. |
| Auth | The Clerk development instance you already use | Works on `*.vercel.app` as is. |

```mermaid
flowchart LR
  B[Browser] --> V[Vercel<br/>Next.js]
  B -- JWT --> C[Convex Cloud]
  C -- "POST /webhook/lendloop/request-event<br/>HMAC + header auth" --> H[HF Space<br/>n8n]
  H -- "GET/POST https://&lt;deployment&gt;.convex.site/n8n/*<br/>HMAC" --> C
  H --> N[(Neon Postgres)]
```

The signing scheme, idempotency and retries don't change. Only the URLs do: `N8N_WEBHOOK_URL` and `CONVEX_HTTP_URL` now point at public HTTPS hosts instead of Docker hostnames.

## Steps

You need `.env` from the quick start, which holds the Clerk keys and optionally `ADMIN_EMAILS`, plus Docker (used only to hash the n8n owner password).

### 1. Create the accounts

Sign up with GitHub or email; none of these asks for a card:
- <https://dashboard.convex.dev>
- <https://console.neon.tech>
- <https://huggingface.co/join>
- <https://vercel.com>

### 2. Generate demo secrets

```bash
./scripts/cloud-setup.sh
```

The script:
- creates `.env.cloud` (gitignored, mode 600) with new HMAC secrets, a webhook token and an n8n encryption key, all separate from your local ones;
- asks once for the n8n owner email and password, and stores only the bcrypt hash;
- stops and tells you which two values to add next.

### 3. Convex Cloud

1. In the Convex dashboard, choose **Create project** and name it `lendloop`.
2. Open **Production → Settings → Deploy key → Generate**.
3. Add it to `.env.cloud` as `CONVEX_DEPLOY_KEY=prod:...`.

### 4. Hugging Face Space

1. Go to **New Space**:
   - **Name:** `lendloop-n8n`
   - **SDK:** Docker (Blank)
   - **Hardware:** CPU basic (free)
   - **Visibility:** **Public**
2. Add `HF_SPACE=<your-hf-name>/lendloop-n8n` to `.env.cloud`.

The Space must be public because private Spaces need a Hugging Face token on every request, and Convex can't send one. A public Space is still protected:
- the editor needs the owner login, which is created from env so nobody can claim the instance first;
- the webhook needs both the header token and a valid HMAC signature;
- the Space repo contains only the Dockerfile, the boot script and the workflow JSON, which are already public on GitHub and hold no secrets.

### 5. Neon

1. Create a project (Postgres 16 or newer, in the region nearest you).
2. Open **Connect** and turn off **Connection pooling**, so you get the direct host. n8n runs migrations and holds its own pool.
3. Note the host, database, user and password for step 6.

### 6. Configure Convex, then the Space

```bash
./scripts/cloud-setup.sh      # again: sets Convex Cloud env vars and deploys the functions
```

It finishes by listing the Space secrets to add, by name only. In the Space, open **Settings → Variables and secrets → New secret** and copy each value from `.env.cloud`, plus the four `DB_POSTGRESDB_*` values from Neon. Then push the Space:

```bash
./scripts/hf-space-push.sh    # git asks for your HF username and a write token
```

The Space builds and boots in about 2–3 minutes. Its **Logs** tab should show `Owner was set up successfully` and `Editor is now accessible`. `https://<hf-name>-lendloop-n8n.hf.space/healthz` returns `{"status":"ok"}`. If a secret is missing, the log names it (values are never shown).

### 7. Vercel

Import the GitHub repo as a new project and set:

| Setting | Value |
|---|---|
| Build command | `npx convex deploy --cmd 'npm run build'` |
| Env `NEXT_PUBLIC_CLERK_PUBLISHABLE_KEY` | from `.env` |
| Env `CLERK_SECRET_KEY` | from `.env` |
| Env `CONVEX_DEPLOY_KEY` | from `.env.cloud` |

`convex deploy --cmd` pushes the Convex functions and injects `NEXT_PUBLIC_CONVEX_URL` into the Next.js build, so you don't set that one yourself.

### 8. Check it end to end

1. Open the Vercel URL and sign in. Your email becomes admin if it is in `ADMIN_EMAILS`.
2. With a second account (or a Clerk test user), request one of your tools.
3. You should see:
   - the Space logs show `[lendloop] request.created -> y***@...`;
   - the Convex dashboard (**Data → automationEvents**) shows the event as `sent`.
4. **Reminders:** in the n8n editor, open "Overdue reminders" and click **Execute workflow**. **Admin → Automation issues** stays empty, and the Convex log shows the signed calls.

## How the free tiers behave

- **Space asleep:** after 48 h without traffic the Space sleeps. The next Convex event wakes it, but the first attempt fails while n8n boots. The retry schedule (30 s, 2 min, 10 min) covers the 2–3 minute cold start, so the notification still arrives. If all four attempts fail, the event is marked `failed` with `lastError`, which is the designed "nothing fails silently" path.
- **Scheduled reminders** (08:00 UTC) only run while the Space is awake. During a review window you can run them by hand as in step 8.
- **Neon compute** suspends when idle and resumes on the next query, adding about a second. The free plan's monthly compute hours cover the demo, but not 24/7 traffic.
- **The editor is read-mostly:** the Space re-imports the workflows from the repo on every boot, so edits made in the n8n editor are replaced. Change the JSON in `n8n/workflows/` and re-run `hf-space-push.sh`.

## Rotating or resetting

- **One secret:** delete its line from `.env.cloud`, re-run `cloud-setup.sh` (which updates Convex), then update the matching Space secret. The Space restarts when a secret changes.
- **n8n owner password:** delete `N8N_INSTANCE_OWNER_PASSWORD_HASH` from `.env.cloud`, re-run the script, then update the Space secret.
- **Never change `N8N_ENCRYPTION_KEY`** while the Neon database has data, because n8n can no longer decrypt the stored credential. To start over, drop and recreate the Neon database, then restart the Space.

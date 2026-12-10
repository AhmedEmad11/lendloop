# Decisions

Ambiguities resolved during the build. Rule applied: pick the more secure or simpler option.

| # | Date | Decision | Why |
|---|---|---|---|
| D1 | 2026-11-19 | `proxy.ts` instead of `middleware.ts` | Next.js 16 renamed the middleware convention. Clerk's `clerkMiddleware()` lives there; it only attaches session state and is not an authorization boundary. |
| D2 | 2026-11-19 | Clerk Core 3 `<Show when="signed-in">` instead of `<SignedIn>` | `<SignedIn>`/`<SignedOut>` were removed in `@clerk/nextjs@7`. |
| D3 | 2026-11-19 | `cacheComponents` / `partialPrefetching` disabled | All data loads client-side via Convex subscriptions; the scaffold defaults add complexity without benefit. |
| D4 | 2026-11-19 | Extra env var `N8N_WEBHOOK_AUTH_TOKEN` | SR-7 requires a Header Auth credential on the n8n Webhook node, so Convex must send a matching header. It is a cheap first gate; the HMAC signature remains the real check. |
| D5 | 2026-11-19 | `@types/node` 24 instead of the scaffold's 20 | vitest 5 requires `@types/node` ≥ 22; local runtime is Node 24. |
| D6 | 2026-11-19 | Docker ports bound to `127.0.0.1` | Local stack should not be reachable from the LAN. |
| D7 | 2026-11-19 | Gitleaks via pinned Docker image when no local binary | No extra install step for reviewers; same scanner in hook and `npm run secrets`. |
| D8 | 2026-11-19 | Convex images from `ghcr.io/convex/*`, pinned by digest; n8n pinned to `2.48.6` | The plan's `ghcr.io/get-convex/*` path now returns 403. Convex publishes no semantic tag, so the digest is the reproducible pin. |
| D9 | 2026-11-19 | `npm run typecheck` runs `next typegen` first | Next 16 route types (`LayoutProps`) are generated, so a fresh clone needs them before `tsc`. |
| D10 | 2026-11-19 | Email and first name come from Clerk JWT claims (`email`, `given_name`), not from the client or a Clerk Backend API call | Clerk's Convex token carries only `sub` by default. Adding two claims keeps identity server-derived (SR-1) and avoids giving Convex the Clerk secret key. |
| D11 | 2026-11-19 | Loan length counts both ends: 20th to 20th is 1 day; max is 30 such days | Matches how people describe a borrow ("3 days" = Fri–Sun). |
| D12 | 2026-11-19 | A tool is unavailable once an approved loan has *started* and is unreturned, including overdue loans | FR-L5's "covering today" would show an overdue, not-yet-returned tool as available. Future approved loans don't block today. |
| D13 | 2026-11-19 | Owner delete with open loans is refused (not silently soft-deleted); all deletes are soft | FR-L7 offers either; refusing is clearer to the owner, and soft delete keeps loan history readable. |
| D14 | 2026-11-19 | Expected failures are `ConvexError({ code, message })` | Stable codes for tests, human messages for inline UI errors. |
| D15 | 2026-11-19 | One pending request per borrower per tool | Prevents request spam on a lender; not in SRS but a minimal guard. |
| D16 | 2026-11-19 | `ADMIN_EMAILS` bootstrap only promotes, never demotes; relies on Clerk verifying primary emails | Avoids lockout by env edits; an unverified email can't be a Clerk primary address. |
| D17 | 2026-11-19 | Signed-in users see a lender's first name and Trusted badge, never their email | Data minimization; email is only used server-side for notifications. |
| D18 | 2026-11-19 | Signed-in pages live under the `(app)` route group; `proxy.ts` redirects signed-out visitors to sign-in | UX only. Pages render nothing until `users.ensure` has registered the caller; every function re-checks on the server. |
| D19 | 2026-11-19 | Destructive actions (delete, decline, cancel, remove, mark returned) go through a native `<dialog>` confirmation | Native dialog gives focus trap, Esc and inert background without a UI library. |
| D20 | 2026-11-19 | Outbound delivery: 4 attempts (now, +30 s, +2 min, +10 min), then `failed` | RR-3's "3 tries at 30 s, 2 min, 10 min" read as three retries after the first attempt. |
| D21 | 2026-11-19 | The overdue endpoint omits loans already reminded (`sent`) today and returns the `idempotencyKey` | The server owns the key format, and a rerun sends no duplicate reminder (RR-1), not just writes no duplicate record. |
| D22 | 2026-11-19 | n8n records an `eventId` as seen only *after* a successful send | Marking it before sending would turn Convex's retry of a failed send into a "duplicate" and lose the notification. |
| D23 | 2026-11-19 | Webhook header-auth header is `X-LendLoop-Auth`; the credential is imported by `scripts/n8n-setup.sh` from `.env` via stdin | Keeps the token out of the repo, the workflow JSON and the n8n container env. |
| D24 | 2026-11-19 | Mock notification channel (masked log line) | SRS allows a logged mock; avoids SMTP setup for reviewers. Swapping in a real node is documented. |
| D25 | 2026-11-19 | The reminder run fails on purpose after writing back any `failed` reminders | Records the per-loan failure (RR-5) *and* triggers the error workflow (RR-4); `continueErrorOutput` alone would hide it. |
| D26 | 2026-11-19 | Manual Trigger added to the reminder workflow | Needed for `n8n execute` (drills) and the editor's "Execute" button; the schedule trigger stays the production path. |
| D27 | 2026-11-19 | Timestamps are unix seconds; the signature covers `timestamp + "." + rawBody` exactly as received | Avoids re-serialization mismatches; n8n reads the raw body via the Webhook node's Raw Body option. |
| D28 | 2026-11-19 | `internal seed:demo` creates demo users with fake Clerk ids | Lets reviewers see the overdue and notification flows without a second Clerk account. Internal, so the browser can't call it. |
| D29 | 2026-11-19 | Supersedes D16: `ADMIN_EMAILS` applies on first sign-in only | Review finding: re-promoting on every sign-in silently undid demotions. Matches SRS 3 ("on first sign-in"). |
| D30 | 2026-11-19 | Cron sweep every 15 min re-queues outbound events untouched for 15 min, or fails them if attempts are exhausted | Convex doesn't retry actions; without this a crash between fetch and bookkeeping leaves an event silently `queued` (rule 7). 15 min > the longest backoff (10 min), so healthy chains are never double-scheduled. |
| D31 | 2026-11-19 | Expired pending requests can't be approved; stale `request.created` deliveries are settled as `sent` with `detail: "skipped: …"` | Review findings: approving past dates made an instantly overdue loan; retried notifications arrived after the cancellation. |
| D32 | 2026-12-10 | Live demo on Vercel + Convex Cloud + n8n on SnapDeploy (uploaded arm64 image) + Neon Postgres | All free with no card. Render now asks for a card, and Hugging Face Docker Spaces need PRO (402). SnapDeploy's 100 h/month suits a review window. Its container disk doesn't persist, so n8n keeps its state in Neon. |
| D33 | 2026-12-10 | The public n8n's owner comes from `N8N_INSTANCE_OWNER_*` env (bcrypt hash) | A fresh public instance would otherwise let the first visitor claim it via the setup page. Webhooks still need header auth + HMAC. |
| D34 | 2026-12-10 | The hosted n8n re-imports the credential and workflows from the image on every boot | The repo stays the source of truth and the credential token comes only from env. Editor changes don't survive a restart, by design. |
| D35 | 2026-12-10 | Demo secrets (`.env.cloud`) are separate from local ones and are pasted into SnapDeploy by the user | A leak of either environment doesn't compromise the other, and secret values never pass through the agent or its tools. |
| D36 | 2026-12-10 | Hosted n8n tuned for 512 MB: `--max-old-space-size=352`, runner heap 96 MB, optional modules disabled | Measured: with Node's default heap cap (~half the cgroup), n8n crashed with an out-of-memory error after the first event. Tuned: ~360 MB steady, no crash over 15 events. |
| D37 | 2026-12-10 | Hosted n8n uses a DB pool of 8 and a 60 s connection wait; Neon is used only by n8n, not wired into the app | Against Neon the default pool (2 connections, 20 s) starved during startup, so webhooks never registered (404). With 8 connections: 0 timeouts, signed event `sent`, replay `duplicate`. The app's data stays in Convex (rule 11: no extra services), so no `neon.ts` or `@neon/*` packages. |
| D38 | 2026-12-11 | Supersedes D34: the hosted n8n doesn't import on boot; `scripts/n8n-sync-remote.sh` imports from a dev machine | On 0.25 vCPU each n8n CLI call boots a full n8n. The 5 import/publish calls kept the port closed about 8 min, and SnapDeploy failed the health check (`PORT_NOT_RESPONDING`). Without them: port open in about 37 s, webhook registered in about 75 s at 0.25 CPU (measured). |

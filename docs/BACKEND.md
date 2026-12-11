# Karma — backend, setup & deploy

Karma keeps every device's data in one Supabase project. Each app is offline-first: the local store is the source of truth, and changes go to the cloud in the background. See [SYNC.md](SYNC.md) for the record format.

```
 iPhone / iPad / Mac (SwiftUI + SwiftData)      Web (React, localStorage + IndexedDB)
            │  supabase-swift                              │  supabase-js (lazy chunk)
            └──────────────┬───────────────────────────────┘
                           ▼
            Supabase project "Karma" (ap-south-1, Mumbai)
            ├─ Auth: email + password, Sign in with Apple
            ├─ Postgres: profiles, records, devices, activity_daily,
            │            client_errors, admin_audit, apple_tokens  (RLS on all)
            ├─ RPCs: push_records, register_device, sign_out_*, delete_my_account, admin_*
            ├─ Realtime: postgres_changes on public.records
            ├─ Edge Functions: apple-token, delete-account
            └─ pg_cron: karma-retention (03:17 daily)
                           ▲
            Admin portal (admin/, React) — staff only, same publishable key
```

## Live configuration

| What | Value |
| --- | --- |
| Supabase org / project | Sumit Personal / **Karma** (`pycllbdahkzwbkfyfzvy`) |
| API URL | `https://pycllbdahkzwbkfyfzvy.supabase.co` |
| Client key | publishable key `sb_publishable_…` — safe to ship in apps (RLS protects the data) |
| Web app | Vercel project `karma`, root `web/`, production `karma-seven-pink.vercel.app` |
| Admin portal | Vercel project `karma-admin`, root `admin/` |
| Native config | `apple/Config/Karma.xcconfig` (ref, publishable key, web host) |

**Never** put the `service_role` / `sb_secret_…` key in any app, the admin portal, `.env` files that get committed, or Vercel variables prefixed `VITE_`. Only the Edge Functions use it, and Supabase injects it there automatically.

## Security model

- **Row Level Security** on every table. Users can only `select` their own rows; all writes go through `SECURITY DEFINER` functions that check `auth.uid()`, suspension, sizes and roles.
- `records`: no direct insert/update/delete from clients. `push_records` does last-writer-wins per record (by device timestamp, future timestamps capped at now+5 min) with a shallow JSON merge so older app versions don't erase fields they don't know.
- `profiles`: users may change only `display_name` (column grant). Role, plan and suspension are admin-only, and an admin can't demote themself.
- Roles: `user`, `support` (read-only admin portal), `admin` (can edit, suspend, sign out, delete). Every admin action is written to `admin_audit`.
- Suspension sets `banned_until`, deletes the user's sessions and blocks `push_records`.
- Deleting an account (in-app on every platform) revokes the Sign in with Apple token, then deletes the auth user; every table cascades.
- `supabase/tests/security_test.sql` runs 18 checks in a transaction that always rolls back. Last run on the live project: **18 passed, 0 failed**.

## Setting it up from scratch

1. Create a Supabase project (any region). In **SQL Editor**, run `supabase/migrations/20261211000000_karma_init.sql`.
2. Run `supabase/tests/security_test.sql` — it reports the results as an error message on purpose so nothing is kept.
3. **Authentication → URL Configuration**: Site URL = your web app URL; add redirect URLs `https://<web-host>/**` (and preview hosts if you use them).
4. **Edge Functions**: deploy `supabase/functions/apple-token` and `delete-account` (the dashboard editor accepts the single-file versions in `supabase/functions/bundles/`). Turn **Verify JWT** off for both — they check the caller's token themselves. With the CLI:
   ```sh
   supabase functions deploy apple-token --no-verify-jwt
   supabase functions deploy delete-account --no-verify-jwt
   ```
5. **Edge Function secrets** (for Apple token revocation):
   `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` (contents of the `.p8`), optional `APPLE_BUNDLE_ID` (default `com.sumitwagh.steady`) and `APPLE_SERVICES_ID` (only for Sign in with Apple on the web).
6. **Authentication → Providers → Apple**: enable, client IDs = `com.sumitwagh.steady` (plus the Services ID if you use web sign-in).
7. Apps:
   - Web: set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` (see `web/.env.example`). `VITE_AUTH_APPLE=1` shows the Apple button on the web once a Services ID exists.
   - Admin: same two variables (see `admin/.env.example`).
   - Native: `SUPABASE_PROJECT_REF`, `SUPABASE_PUBLISHABLE_KEY`, `KARMA_WEB_HOST` in `apple/Config/Karma.xcconfig`, or override in an untracked `Karma.local.xcconfig`.
8. Make yourself an admin after signing up once:
   ```sql
   update public.profiles set role = 'admin'
   where id = (select id from auth.users where email = 'you@example.com');
   ```

## Email

Supabase's built-in email sender is limited to a few messages an hour and is meant for testing. Before real users sign up, add a custom SMTP provider (for example Resend, Postmark or Amazon SES) under **Authentication → Emails → SMTP Settings**, using a domain you own, and adjust the email templates.

## Plans & limits

- Free Supabase projects **pause after a week without activity** and have no backups. Use the Pro plan before App Review and launch so the backend is always on.
- Legacy JWT `anon`/`service_role` keys are being retired; Karma already uses the publishable key in clients and reads either `SUPABASE_SERVICE_ROLE_KEY` or `SUPABASE_SECRET_KEYS` in functions.

## Deploying changes

- **Database**: add a new file under `supabase/migrations/` and run it (SQL Editor or `supabase db push`). Never edit an applied migration.
- **Web / admin**: push to `main`; Vercel builds `web/` and `admin/`.
- **Native**: see [APP_STORE.md](APP_STORE.md).

## Monitoring

The admin portal shows users, activity, sync health (pushes, conflicts, stale devices) and client error reports. Supabase's dashboard has database, auth and function logs, and **Advisors** for security/performance lints.

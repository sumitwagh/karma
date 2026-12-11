# Karma — release checklist

Status as of 12 Dec 2026. ✅ verified · ⏳ pending (Claude can do it) · 👤 needs you or your Apple account.

## Backend (Supabase project "Karma", Mumbai)

- ✅ Schema, RLS on all 7 tables, 23 functions, realtime on `records`, daily retention job.
- ✅ Security tests on the live database: 18/18 passed (isolation between users, no direct writes, role changes refused, suspension blocks sync, deletion cascades, anonymous sees nothing).
- ✅ Edge Functions `apple-token` and `delete-account` deployed (JWT check done inside the functions).
- ✅ Auth redirect URLs set for production and Vercel previews.
- 👤 Apple provider + Edge Function secrets `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` (needs the Sign in with Apple key from your Apple account). Until then, Sign in with Apple can't complete and Apple token revocation is skipped.
- 👤 Custom SMTP (Resend/Postmark/SES with your domain). The built-in sender allows only a few emails an hour.
- 👤 Upgrade to Supabase Pro before App Review (free projects pause after a week idle; no backups).

## End-to-end tests run on staging (web, 12 Dec 2026)

Throwaway accounts were created for this and deleted afterwards.

- ✅ Email sign-in; wrong-account data isolation (a second account saw none of the first one's data).
- ✅ First sign-in with guest data asks “Add it to my account / Don't add”; choosing Add uploaded 94 records across 12 types with no duplicates.
- ✅ Realtime: an edit pushed from another “device” appeared on the web within a second, and fields it didn't send (date, list, priority) were kept.
- ✅ Web → cloud: a new task reached the database in ~2 s.
- ✅ Offline: status showed “Offline · 1 change waiting”; a task added offline uploaded on reconnect, and a task added on another device meanwhile came down. Result: 10 tasks, 10 distinct, no duplicates.
- ✅ Conflicts: an older edit from another device was rejected and counted as a conflict; a delete from another device removed the task on the web.
- ✅ Profile name saved to the account and restored after signing back in.
- ✅ Sign out clears this browser, its device entry and its session; signing back in restores everything from the cloud.
- ✅ In-app account deletion (type DELETE): user, records and profile removed, audit row written.
- ✅ Admin functions as an admin account: overview, user list, sync health (showed the 1 conflict). Non-staff refused (security tests).
- ✅ Fixed during testing: the sign-in sheet kept a typed password after closing; the previous account's name stayed on screen after signing out (web and native).
- 👤 Password reset and sign-up confirmation emails: need a real inbox (do it with your own account).
- 👤 Sign in with Apple (iPhone, Mac, web): after the Apple setup above.
- ⏳/👤 Native cross-device sync: the Mac and iPhone builds compile and run, but signing them in needs your account. Your Mac app has your real data, so I didn't sign it into a test account.

## Admin portal

- ✅ Deployed: Vercel project `karma-admin` (`karma-admin-five.vercel.app`, currently built from the `accounts-sync` branch). Vercel's login protection is also on for it — a second lock in front of the staff-only sign-in.
- 👤 Sign up in the app with sumit_wagh@hotmail.com and confirm the email, then I make that account `admin`.

## Apple / App Store

- ✅ Build settings, entitlements (iCloud and push removed), privacy manifests, permission strings, encryption flag, version/build in `Karma.xcconfig`.
- ✅ Account deletion in-app on all platforms (Guideline 5.1.1(v)); Apple token revocation is implemented.
- ✅ Privacy Policy, Terms and Support pages on the web app (`/privacy`, `/terms`, `/support`).
- 👤 App ID: enable Sign in with Apple + App Groups, disable iCloud + Push.
- 👤 Sign in with Apple key (.p8) → Supabase secrets.
- 👤 App Store Connect app record, privacy “nutrition label” (answers in APP_STORE.md §5), age rating, pricing, category.
- 👤 Archive and upload the iOS and Mac builds (Xcode › Product › Archive), then TestFlight.
- 👤 Demo account for App Review (an email you control; I can create and confirm it).
- ⏳ App Store screenshots from the simulators (sizes in APP_STORE.md §7).

## Go-live

- ⏳ Merge `accounts-sync` into `main` (deploys production web + admin).
- ⏳ Check the production site's security headers and Content-Security-Policy once it's live.

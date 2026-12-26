# Karma — TestFlight & App Store pack

Everything needed to ship Karma for **iPhone, iPad and Mac** (one App Store record, universal
purchase). TestFlight first; App Store review second. Items marked **YOU** need your Apple
Developer account, a decision, or a device.

## 1. Build configuration (done in the project)

| Item | Value |
|---|---|
| Bundle IDs | `com.sumitwagh.steady` (app), `com.sumitwagh.steady.widgets` (widget extension) |
| Display name | Karma |
| Team | `D69S8L2V46` (Automatic signing) |
| Version / build | `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `apple/Config/Karma.xcconfig` — bump the build for every upload |
| Platforms | iOS/iPadOS 18+, macOS 15+ (built with the iOS 27.2 / macOS 27.2 SDKs; App Store Connect requires the iOS 26 SDK or later since 28 Apr 2026) |
| Capabilities | Sign in with Apple · App Groups (`group.com.sumitwagh.steady`) · Calendars (read) · App Sandbox + outgoing network (Mac) · Hardened Runtime (Mac) |
| Removed | iCloud/CloudKit, push notifications and the remote-notification background mode (no longer used after moving sync to the Karma account) |
| Encryption | `ITSAppUsesNonExemptEncryption = NO` (only standard HTTPS/TLS and Apple CryptoKit hashing) — no export compliance documents needed |
| Privacy manifests | `Steady/Resources/PrivacyInfo.xcprivacy`, `SteadyWidgets/PrivacyInfo.xcprivacy` (no tracking; collected data types; UserDefaults CA92.1 + 1C8F.1; file timestamp C617.1 for the Supabase SDK) |
| Permission strings | Calendars: “Karma shows your calendar events next to your tasks. Events are read-only.” · Face ID: “Karma uses Face ID to keep your manifestations private.” Notifications are requested in context (reminders, badge). |
| Third-party SDKs | supabase-swift 2.x (+ swift-crypto, swift-http-types, swift-clocks, swift-concurrency-extras, xctest-dynamic-overlay, swift-asn1). No analytics, ads or tracking SDKs. |

## 2. One-time setup in your Apple Developer account (**YOU**)

1. **Identifiers** (developer.apple.com › Certificates, IDs & Profiles): confirm the App ID `com.sumitwagh.steady` has **Sign in with Apple** and **App Groups** enabled; disable **iCloud** and **Push Notifications** on it (no longer used). Same for `…steady.widgets` (App Groups).
2. **Sign in with Apple key**: Keys › “+” › enable *Sign in with Apple* › configure with the primary App ID › download the `.p8` (only once). Note the **Key ID** and your **Team ID**. These go into Supabase as Edge Function secrets (see `docs/BACKEND.md`) so account deletion can revoke Apple tokens.
3. **Sign in with Apple on the web** (optional): Identifiers › Services IDs › e.g. `com.sumitwagh.karma.web`, enable Sign in with Apple, domain = your web domain, return URL = `https://<project-ref>.supabase.co/auth/v1/callback`. Add it in Supabase › Auth › Providers › Apple, and set `VITE_AUTH_APPLE=1` on Vercel.
4. **App Store Connect › Apps › “+” New App**: platforms iOS **and** macOS, name (see §4), primary language English (U.K. or U.S.), bundle ID `com.sumitwagh.steady`, SKU e.g. `karma-001`, user access Full.

## 3. TestFlight (**YOU**, ~20 minutes)

1. In `apple/Config/Karma.xcconfig` set the Supabase project ref + publishable key (already filled in once the backend exists) and bump `CURRENT_PROJECT_VERSION`.
2. Open `apple/Steady.xcodeproj` in Xcode › scheme **Steady** › destination **Any iOS Device (arm64)** › **Product › Archive**.
3. Organizer › **Distribute App › App Store Connect › Upload** (automatic signing creates the distribution certificate and profiles).
4. Repeat with destination **Any Mac** for the macOS build (same version/build numbers are fine per platform).
5. App Store Connect › TestFlight: builds appear after processing (5–30 min). Fill **Test Information** (feedback email `hello@sumitwagh.com`, beta description, the review notes below).
6. **Internal testing**: add yourself and up to 100 team members — no review needed. Install with the TestFlight app on iPhone/iPad/Mac.
7. **External testing** (up to 10,000 people, public link optional): create a group, add the build → the first build of each version goes through Beta App Review (usually < 48 h).

## 4. App Store metadata (drafts — edit freely)

**Name (≤ 30):** Karma: Tasks & Habits  *(“Karma” alone is very likely taken; App Store Connect tells you when you create the record)*
**Subtitle (≤ 30):** Tasks, habits, focus & goals
**Category:** Productivity (secondary: Lifestyle)
**Promotional text (≤ 170):** Plan your day, build habits that stick and focus without the noise. Karma keeps everything in sync across iPhone, iPad, Mac and the web, even offline.
**Keywords (≤ 100):** `to do,todo,planner,habit tracker,pomodoro,focus timer,goals,routine,checklist,streak,reminder,list`

**Description:**

> Focus on the action. Trust the process. Let go of the outcome.
>
> Karma brings your tasks, habits, focus sessions and goals into one calm place, inspired by the Bhagavad Gita’s idea of karma yoga: do the work well, and let the results follow.
>
> TASKS THAT STAY OUT OF YOUR WAY
> • Inbox, Today, Upcoming, Anytime and Someday, plus your own lists and boards
> • Type naturally: “Call Sam tomorrow 9am !high”
> • Priorities, checklists, tags, reminders and an Eisenhower matrix
>
> HABITS THAT RESPECT REST DAYS
> • Daily, specific days or a number of times a week
> • Check in from Today, the calendar or a widget; streaks and gentle milestones
>
> FOCUS, CALENDAR AND COUNTDOWNS
> • Pomodoro timer with Live Activity, a compact calendar that folds to one week, countdowns to the days that matter
>
> MANIFEST YOUR GOALS
> • Track goals by amount, milestones or days, with affirmations and reflections
> • Optional Face ID / PIN lock keeps them private
>
> YOUR DATA, YOUR CHOICE
> • Use Karma without an account, or sign in with Apple or email to sync across iPhone, iPad, Mac and the web
> • Works fully offline; changes sync the moment you’re back
> • No ads, no tracking. Delete your account any time, right in the app.

**URLs:** Privacy Policy `https://<web-host>/privacy` · Support `https://<web-host>/support` · Marketing (optional) `https://<web-host>/`
**Copyright:** © 2026 Sumit Wagh
**Age rating:** answer “None/No” to every content question → **4+**. No user-generated content is shared with others; no web browsing; no gambling; no contests.
**Pricing:** Free. **Availability:** all regions (or your choice).

## 5. App Privacy (“nutrition label”) answers

Tracking: **No** (no data is used for tracking; no data brokers; no ad networks).

| Data type (App Store Connect name) | Collected | Linked to user | Used for tracking | Purpose |
|---|---|---|---|---|
| Contact Info › Email Address | Yes | Yes | No | App Functionality |
| Contact Info › Name | Yes (optional) | Yes | No | App Functionality |
| User Content › Other User Content (tasks, habits, goals, notes) | Yes | Yes | No | App Functionality |
| Identifiers › User ID | Yes | Yes | No | App Functionality |
| Identifiers › Device ID (random per-install ID, not IDFA/IDFV) | Yes | Yes | No | App Functionality |
| Usage Data › Product Interaction (daily open/sync counts) | Yes | Yes | No | Analytics |
| Diagnostics › Other Diagnostic Data (sync/sign-in error reports) | Yes | Yes | No | App Functionality |
| User Content › Photos or Videos (vision-board pictures and book covers you add; signed-in users only) | Yes | Yes | No | App Functionality |

Not collected: location, contacts, health, financial info, browsing/search history, audio, purchases, sensitive info, crash logs (Apple’s own crash reports are separate and opt-in by the user). Calendar events are read on-device only and never leave it.
Guests (no account) — nothing is collected.

Book search sends the typed search text to Open Library (a third-party service) and loads cover images from it. Open Library is not an advertising or tracking network; disclose it in the App Review notes.

## 6. App Review notes (paste into App Store Connect)

> Karma works without an account: tap “Continue without account” on the last onboarding page. Everything is stored on the device.
>
> To review sync and account features, sign in with the demo account (Settings › Account › Sign in with Email):
> Email: **(see your password manager — created during setup)**  Password: **(same)**
> The demo account has sample tasks, habits and goals. Changes sync to the web app at https://<web-host>/ (sign in with the same account).
>
> Sign in with Apple is also offered. Account deletion: Settings › Account › Delete Account (type DELETE to confirm). It permanently deletes the account and data on the server and revokes Sign in with Apple tokens.
>
> Optional permissions: Calendar (shows events read-only next to tasks; Settings › Calendar), notifications (reminders and the app icon badge), Face ID (optional Manifest privacy lock).
> No in-app purchases. No user-generated content is shared between users.

## 7. Screenshots (**YOU** pick; captured from the real app)

Required: iPhone with Dynamic Island (6.9″ 1320×2868 or 6.3″ 1206×2622), iPad 13″ 2064×2752 (Karma supports iPad), Mac 2880×1800 (16:10). Up to 10 per size; first three matter most. Suggested order: Today with habits → compact calendar → habit card/streaks → Manifest goal → focus timer → sync across devices (Settings › Account).

## 8. Pre-release checklist

See `docs/RELEASE_CHECKLIST.md` for what's verified, what's pending, and what needs you.

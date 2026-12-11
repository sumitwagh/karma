# Karma

> **Karmaṇy-evādhikāras te mā phaleṣhu kadāchana**
> You have a right to your actions, never to their fruits. — *Bhagavad Gita 2.47*
>
> *Focus on the action. Trust the process. Let go of the outcome.*

Karma is a calm productivity app — tasks with priorities, habits with goals and streaks, a focus timer, a calendar and gentle statistics — in two forms that share one design language:

| | Folder | Stack |
|---|---|---|
| **iPhone & Mac** | [`apple/`](apple/) | Swift 6 · SwiftUI · SwiftData + CloudKit · WidgetKit · App Intents · Live Activities |
| **Web** (desktop, tablet, mobile) | [`web/`](web/) | React 19 · TypeScript · Vite · Recharts · localStorage |

## What's new (Dec 2026)

- **New identity** — the Devanagari wordmark कर्म is the logo and app icon on iPhone, Mac (Dock) and the web, with a warmer "soil & sage" palette (cream, olive, soil brown) and serif titles.
- **Recently completed** — a folded section at the bottom of each list (completed today in Today; the last 7 days elsewhere) with a link to the Logbook.
- **Deadline picker** — Today / Tomorrow / Set a Date, then a large month calendar, optional time and Remove Date. A sheet on iPhone and mobile web, a popover on Mac and desktop web.
- **Calendar** — compact (about half the screen) and foldable to one week, like TickTick, with Day / Week / Month, the day's agenda alongside, and habits you can check in directly from the calendar. Mac can switch to a full-window month.
- **Kanban on Mac** — the board uses the full width; the task details slide in as an inspector only when a card is selected, and the side panel returns in list view.
- **Sync status on Mac** — animated while syncing, with synced / failed / offline / on-this-device states and a details popover.
- **App icon badge** — counts today's and overdue tasks plus the Inbox by default (configurable in Settings › Sounds & Badges); shows in the Mac Dock without extra permission, and on iPhone after notifications are allowed.
- **Gestures (web)** — swipe a task right to complete, left to delete (with Undo); swipe the calendar to change month.
- **Fixes** — guests can always reach Settings and sign in from Settings › Account; Settings on iPhone is now part of the More tab's navigation path.

## Web

```bash
cd web
npm install
npm run dev      # http://localhost:5173
npm run build    # static site in web/dist
```

Data is saved in the browser (localStorage). Export / import a JSON backup from **Settings › Data**. The web app does not sync with the iCloud data of the native apps.

Deploy on Vercel with **Root Directory = `web`** (framework preset: Vite).

## iPhone & Mac

Open `apple/Steady.xcodeproj` in Xcode 26+, pick the **Steady** scheme and run on an iPhone simulator or *My Mac*. See [`apple/README.md`](apple/README.md) for signing, iCloud and widget setup.

# Karma sync — design and record format

Karma is **offline-first**. Every app (iPhone/iPad, Mac, web) keeps a complete local copy and
works the same with or without a connection. A signed-in device syncs that copy with the
Karma account through Supabase.

## How it works

```
 local store (SwiftData / localStorage)
        │  every save
        ▼
 project() → records {entity, id, payload}      ← same format on every platform
        │  hash each payload, compare with the "last in sync" snapshot
        ▼
 changed / deleted records ──► push_records()  (Postgres function, one transaction per batch)
                                 │  per record: newest edit wins (client_ts = when the edit
                                 │  was made on the device); payload keys are merged so a
                                 │  platform never erases fields it doesn't know
                                 ▼
                              public.records ──► Realtime ──► other signed-in devices
                                 │                                   │
                                 └── rejected (older) edits return   └── apply → local store
                                     the server copy to the sender
```

* **Push**: after a save (debounced ~1 s), when the app goes to the background, and when the
  connection returns. Up to 400 records per call.
* **Pull**: on launch, on returning to the foreground, when the connection returns and every
  5 minutes on the web as a safety net. Incremental by `updated_at` (with a 30 s overlap).
* **Realtime**: while the app is in the foreground, row changes stream in over a WebSocket
  (Supabase Realtime, filtered by `user_id`, protected by RLS). The Apple apps drop the socket
  in the background to save battery.
* **Local edits win locally until pushed**: a pulled record never overwrites a record with an
  unsent local edit; the push settles it on the server, which returns the winner.
* **Deletes** are tombstones (`deleted = true`) so offline devices learn about them. They're
  purged after 90 days; a device that was offline longer does a full reconcile.
* **Safety net**: if a push would delete most synced records at once (cleared storage, a bug),
  the device refuses and restores from the account instead — unless the user deliberately chose
  *Delete all data / Load sample data / Import*.
* **First sign-in on a device with data**: the user chooses to add it to the account or leave
  it out. Server copies win for anything both have; IDs are UUIDs, so nothing duplicates.
* **Web tabs**: one tab per browser syncs (Web Locks); others follow via the shared store.

## Record format

`public.records (user_id, entity, id, payload jsonb, deleted, client_ts, device_id, updated_at)`

Conventions: IDs are lower-case strings (UUIDs from the Apple apps, short random IDs from the
web). Colours are 6-digit upper-case hex without `#`. **Instants** are ISO-8601 UTC
(`2026-12-11T07:29:00.000Z`). **Calendar days** are `yyyy-MM-dd` in the user's local calendar
(a due date or check-in day is a day, not an instant). Missing keys mean "unchanged" (the
server merges); `null` means "cleared".

| entity | id | payload |
|---|---|---|
| `settings` | `main` | `theme` (system/light/dark), `sound`, `celebrations`, `milestones`, `focusMinutes`, `shortBreak`, `longBreak`, `longBreakEvery`, `autoStartBreaks`, `taskSort` (date/priority/title), `badge`, `weekStartsOn`*, `name`* |
| `list` | uuid | `name`, `emoji`, `icon` (SF Symbol), `color`, `notes`, `sort`, `viewMode` (list/board), `createdAt` |
| `section` | uuid | `listId`, `name`, `sort` |
| `tag` | uuid | `name`, `color` |
| `task` | uuid | `title`, `notes`, `priority` 0–3, `bucket` (inbox/anytime/someday), `dueDate` (day), `dueTime` (`HH:mm` or null), `listId`, `sectionId`, `tagIds[]`, `completed`, `completedAt`, `createdAt`, `sort`, `durationMinutes`, `reminderAt`, `evening`, `urgent` |
| `checklist_item` | uuid | `taskId`, `title`, `done`, `sort` |
| `habit` | uuid | `name`, `subtitle`, `icon` (SF Symbol), `emoji`, `color`, `frequency` (daily/weekly/specificDays), `weekdays[]` (0 = Sun … 6 = Sat), `weeklyTarget`, `goalType` (all/amount), `target`, `unit`, `startDate`, `endDate` (days), `goalDays`, `achievedAt`, `reminderMinutes`, `archived`, `createdAt`, `sort` |
| `habit_log` | `{habitId}_{yyyy-MM-dd}` | `habitId`, `day`, `count`, `note` — deterministic ID, so a check-in on two devices is one record |
| `focus_session` | uuid | `startedAt`, `endedAt`, `plannedSeconds`, `actualSeconds`, `kind` (focus/shortBreak/longBreak), `completed`, `taskId` |
| `countdown` | uuid | `title`, `emoji`, `date` (day), `color`, `notes`, `pinned`, `createdAt` |
| `manifestation` | uuid | `title`, `details`, `category`, `tracking` (amount/milestones/days), `status` (notStarted/inProgress/completed/paused), `target`, `baseline`, `unit`, `startDate`, `deadline` (days), `affirmation`, `color`, `icon`, `sort`, `createdAt`, `completedAt`, `celebrated`, `pinned`* |
| `manifest_milestone` | uuid | `manifestationId`, `title`, `done`, `doneAt`, `sort` |
| `manifest_entry` | uuid | `manifestationId`, `date` (instant), `amount`, `note` |
| `manifest_note` | uuid | `manifestationId`, `text`, `kind` (affirmation/reason/reflection), `createdAt` |

\* web only today; preserved by the other platforms through the server-side merge.

Implementations: `web/src/cloud/canonical.ts` + `sync.ts`, `apple/Steady/Cloud/SyncMapper.swift` + `CloudSync.swift`,
`supabase/migrations/*_karma_init.sql` (`push_records`).

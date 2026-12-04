# Steady — Design Brief

Steady combines the calm of Things 3 with the depth of TickTick and a little of Headspace's warmth.
Each rule below comes from the three references: the TickTick Mac window, the Things 3 iPhone/Mac
pair, and the habit-card video.

## 1. What we take from each reference

| Reference | Keep | Leave out |
|---|---|---|
| **Things 3** | Quiet sidebar with no chrome; big bold list titles (`Prepare Presentation`); one-line notes under the title; checklist rows with hairline separators; section headers in the accent colour; meta shown as quiet pills (`Nov 13`, `Important`); the "This Evening" sub-group | Its blue-only palette; the hidden power features |
| **TickTick** | Three-pane Mac layout (sidebar 260 → list 480 → detail flexible); smart date groups (`Today 4`, `Tomorrow 3`, `Next 7 Days 3`) with a collapsible chevron and a muted count; right-aligned blue times (`07:00`, `Mon`); a slim icon rail for tools (Calendar, Habits, Focus, Matrix, Countdown) | Dense rails of colour dots; the heavy toolbar |
| **Habit video** | White card with 20pt radius on a warm grey canvas; green success colour; pie-segment day circle; rows sliding into `Done (n)`; flame turning orange; streak number rolling up | — |
| **Headspace** | Warm, rounded illustrations made of simple shapes; encouraging copy; soft blobs in onboarding and empty states | Characters and mascots |

## 2. Layout

- **Mac**: `NavigationSplitView` with three columns. The sidebar holds a tool switcher (Tasks, Calendar,
  Habits, Focus, Matrix, Countdown) as an icon row at the top, then smart lists, then custom lists
  (emoji + name + count). The content column holds the list, with a large title and grouped rows.
  The detail column holds the task inspector: title, notes, checklist, date/priority/tags pills.
- **iPhone**: a 5-tab `TabView` (Tasks · Calendar · Habits · Focus · More). Tasks pushes Things-style:
  home → list → task sheet. Matrix, Countdown and Settings sit under More.
- Content width is capped at 720pt on the Mac so long lines stay readable.

## 3. Spacing (4-pt grid)

`xxs 2 · xs 4 · s 8 · m 12 · l 16 · xl 24 · xxl 32 · xxxl 48`

- Row: 44pt minimum height (iOS hit target), 12pt vertical padding, 16pt horizontal padding.
- Group header: 24pt top gap, 8pt bottom gap.
- Cards: 20pt inner padding, 20pt corner radius (continuous), 16pt gap between cards.

## 4. Typography: SF Pro, Dynamic Type everywhere

| Token | Style | Use |
|---|---|---|
| `display` | largeTitle, bold, rounded off | List title ("Inbox", "Prepare Presentation") |
| `title` | title3, semibold | Card titles ("Today", "All done") |
| `headline` | headline | Group headers ("Today 4") |
| `body` | body | Task titles |
| `meta` | subheadline, monospacedDigit | Times and dates on the right |
| `caption` | caption, secondary | Subtitles ("8 glasses"), counts |

Numbers that change (timers, streaks, counts) use `.monospacedDigit()` and `.contentTransition(.numericText())`.

## 5. Colour

One primary accent per role, all soft:

| Role | Light | Dark |
|---|---|---|
| Canvas | `#F4F3F1` warm grey | `#111113` |
| Surface (cards, panes) | `#FFFFFF` | `#1C1C1F` |
| Ink / secondary / tertiary | `#1A1A1A` / 55% / 30% | `#F2F2F2` / 60% / 32% |
| Hairline | 8% ink | 10% ink |
| **Accent (tasks, links, times)** | `#2F6BFF` | `#5B8CFF` |
| **Success (habits, done)** | `#1F9D55` | `#34C772` |
| Streak flame (all done) | `#F2711C` | `#FF8A3D` |
| Priority high / med / low | `#E5484D` / `#F5A524` / `#2F6BFF` | slightly lighter |

Success-tinted icon backgrounds use the success colour at 12% opacity (the light-green bubbles
in the video).

## 6. Motion: Emil Kowalski's principles, adapted to SwiftUI

1. **Every animation has a job**: it confirms an action, shows where something went, or ties two
   states together. Decorative loops are not allowed.
2. **Fast**: 150–300ms. Interface feedback (press, check) runs about 150ms; layout moves
   (row → Done) about 300ms.
3. **Springs, not curves**: `snappy` = `.spring(duration: 0.3, bounce: 0.15)`;
   `gentle` = `.spring(duration: 0.4, bounce: 0)`; `press` = `.spring(duration: 0.15)`.
4. **Ease-out on entry, never ease-in.** Things should arrive quickly and settle.
5. **Exits are faster than entrances** (about 70% of the entry duration).
6. **Animate transform and opacity only.** No frame or blur animation on large surfaces.
7. **Interruptible**: springs keep their velocity, so unchecking mid-move reverses smoothly.
8. **Reduce Motion**: movement is swapped for a cross-fade (`Motion.animation(_:)` returns
   `.easeOut(0.15)` when the setting is on), and celebratory bursts are skipped.
9. **Haptics pair with state changes**, not with taps: `.success` on complete, `.selection` on
   drag-over, `.impact(.soft)` on uncheck. Tools: `matchedGeometryEffect` (rows moving between
   groups and kanban cards), `.contentTransition(.numericText())` (counts, streaks, timer),
   `KeyframeAnimator` (checkbox pop, flame flare), `PhaseAnimator` (success bursts, under 1.2s
   and tap to skip).

## 7. Signature interactions

- **Checkbox → done** (Things): the circle fills with the accent colour (scale 0.85 → 1.08 → 1,
  150ms), the check draws in with `trim`, the title fades to secondary with a strike-through, and
  after 450ms the row leaves the list (so a mis-tap can be undone in time).
- **Habit card** (video spec): the check pops, the row moves via `matchedGeometryEffect` into
  `Done (n)`, and today's pie gains a segment. When everything is done: the title becomes
  "All done", the flame turns orange with a flare, the streak rolls 12 → 13, and the pie becomes
  a solid check.
- **Kanban**: cards lift (scale 1.03 and a shadow) while dragging, and columns highlight on
  drag-over with a selection haptic.

## 8. Icons

Phosphor, **Fill** weight only, always through `Icon(.name)` so the weight can't drift. Sizes: 16
(inline meta), 20 (rows and sidebar), 24 (tab bar), 28 (habit bubbles). Icons are template
images, tinted with `foregroundStyle`.

## 9. Voice

Short, warm and encouraging. Empty Today: "Nothing due today. Enjoy the space." Habits all done:
"All done. See you tomorrow." No exclamation marks unless something was actually achieved.

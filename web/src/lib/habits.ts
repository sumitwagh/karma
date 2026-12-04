import type { Habit } from './types';
import { addDays, dkey, parseKey, startOfDay, startOfWeek, today } from './dates';

export const MILESTONES = [3, 7, 14, 21, 30, 50, 66, 100, 150, 200, 365, 500, 1000];

export function amount(h: Habit, key: string): number { return h.logs[key] ?? 0; }
export function dailyTarget(h: Habit): number { return h.goalType === 'amount' ? Math.max(1, h.target) : 1; }
export function isDone(h: Habit, key: string): boolean { return amount(h, key) >= dailyTarget(h); }

/** First day the habit counts from: its start date, or an earlier back-filled log. */
export function effectiveStart(h: Habit): Date {
  let start = parseKey(h.startDate);
  for (const k of Object.keys(h.logs)) {
    if (h.logs[k] > 0) { const d = parseKey(k); if (d < start) start = d; }
  }
  return start;
}

export function isScheduled(h: Habit, d: Date): boolean {
  const day = startOfDay(d);
  if (day < startOfDay(effectiveStart(h))) return false;
  if (h.endDate && day > parseKey(h.endDate)) return false;
  if (h.frequency === 'specificDays') return h.weekdays.includes(day.getDay());
  return true; // daily, and weekly habits are “any day this week”
}

export function activeOn(habits: Habit[], d: Date): Habit[] {
  return habits.filter(h => !h.archived && h.frequency !== 'weekly' && isScheduled(h, d));
}

/** Consecutive scheduled days completed, counting back from today (today may still be open). */
export function streak(h: Habit, from: Date = today()): number {
  if (h.frequency === 'weekly') return weeklyStreak(h, from);
  const start = startOfDay(effectiveStart(h));
  let d = startOfDay(from);
  let n = 0;
  if (!isDone(h, dkey(d))) d = addDays(d, -1); // today not done yet doesn't break the streak
  while (d >= start) {
    if (isScheduled(h, d)) {
      if (isDone(h, dkey(d))) n++;
      else break;
    }
    d = addDays(d, -1);
  }
  return n;
}

export function bestStreak(h: Habit): number {
  if (h.frequency === 'weekly') return weeklyBest(h);
  const start = startOfDay(effectiveStart(h));
  let best = 0, run = 0;
  for (let d = start; d <= today(); d = addDays(d, 1)) {
    if (!isScheduled(h, d)) continue;
    if (isDone(h, dkey(d))) { run++; best = Math.max(best, run); }
    else if (dkey(d) !== dkey(today())) run = 0;
  }
  return best;
}

function weekCount(h: Habit, weekStart: Date): number {
  let n = 0;
  for (let i = 0; i < 7; i++) if (isDone(h, dkey(addDays(weekStart, i)))) n++;
  return n;
}

function weeklyStreak(h: Habit, from: Date): number {
  let w = startOfWeek(from);
  let n = 0;
  if (weekCount(h, w) < h.timesPerWeek) w = addDays(w, -7);
  const start = effectiveStart(h);
  while (addDays(w, 6) >= start) {
    if (weekCount(h, w) >= h.timesPerWeek) { n++; w = addDays(w, -7); } else break;
  }
  return n;
}

function weeklyBest(h: Habit): number {
  let w = startOfWeek(effectiveStart(h));
  let best = 0, run = 0;
  while (w <= today()) {
    if (weekCount(h, w) >= h.timesPerWeek) { run++; best = Math.max(best, run); } else if (addDays(w, 6) < today()) run = 0;
    w = addDays(w, 7);
  }
  return best;
}

export function completedDays(h: Habit): number {
  return Object.keys(h.logs).filter(k => isDone(h, k)).length;
}

export function goalProgress(h: Habit): number {
  if (h.goalDays <= 0) return 0;
  return Math.min(1, completedDays(h) / h.goalDays);
}

/** Share of scheduled days completed in the last `days` days (0–1). */
export function rate(h: Habit, days = 30): number {
  let sched = 0, done = 0;
  for (let i = 0; i < days; i++) {
    const d = addDays(today(), -i);
    if (!isScheduled(h, d)) continue;
    if (i === 0 && !isDone(h, dkey(d))) continue; // today still open
    sched++;
    if (isDone(h, dkey(d))) done++;
  }
  return sched ? done / sched : 0;
}

/** All-habit streak: days on which every scheduled daily habit was done. */
export function perfectStreak(habits: Habit[]): number {
  let d = today();
  let n = 0;
  const allDone = (day: Date) => {
    const act = activeOn(habits, day);
    return act.length > 0 && act.every(h => isDone(h, dkey(day)));
  };
  if (!allDone(d)) d = addDays(d, -1);
  for (let i = 0; i < 2000; i++) {
    const act = activeOn(habits, d);
    if (act.length === 0) { if (habits.every(h => d < effectiveStart(h))) break; d = addDays(d, -1); continue; }
    if (allDone(d)) { n++; d = addDays(d, -1); } else break;
  }
  return n;
}

export function frequencyLabel(h: Habit): string {
  if (h.frequency === 'daily') return 'Every day';
  if (h.frequency === 'weekly') return `${h.timesPerWeek}× a week`;
  const names = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  const sorted = [...h.weekdays].sort();
  if (sorted.join() === '1,2,3,4,5') return 'Weekdays';
  if (sorted.join() === '0,6') return 'Weekends';
  return sorted.map(i => names[i]).join(', ');
}

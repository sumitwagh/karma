import type { DB } from './types';
import { activeOn, isDone } from './habits';
import { addDays, dkey, startOfDay, startOfMonth, startOfWeek, today } from './dates';
import { isHiddenTask } from './lockbox';

/** Tasks of locked lists don't count while they're locked (nothing about them is readable). */
const vis = (db: DB) => db.tasks.filter(t => !isHiddenTask(t));

export type Range = 'day' | 'week' | 'month';
export interface Point { label: string; value: number }

function buckets(range: Range): [Date, Date, string][] {
  const t = today();
  if (range === 'day') {
    return Array.from({ length: 7 }, (_, i) => {
      const s = addDays(t, i - 6);
      return [s, addDays(s, 1), i === 6 ? 'Today' : String(s.getDate())];
    });
  }
  if (range === 'week') {
    const w = startOfWeek(t);
    return Array.from({ length: 6 }, (_, i) => {
      const s = addDays(w, (i - 5) * 7);
      return [s, addDays(s, 7), i === 5 ? 'This wk' : s.toLocaleDateString(undefined, { day: 'numeric', month: 'short' })];
    });
  }
  const m = startOfMonth(t);
  return Array.from({ length: 6 }, (_, i) => {
    const s = new Date(m.getFullYear(), m.getMonth() + i - 5, 1);
    return [s, new Date(s.getFullYear(), s.getMonth() + 1, 1), s.toLocaleDateString(undefined, { month: 'short' })];
  });
}

const inRange = (iso: string | null, s: Date, e: Date) => {
  if (!iso) return false;
  const d = new Date(iso);
  return d >= s && d < e;
};

export function completionCurve(db: DB, r: Range): Point[] {
  return buckets(r).map(([s, e, label]) => ({ label, value: vis(db).filter(t => inRange(t.completedAt, s, e)).length }));
}

export function completionRate(db: DB, r: Range): Point[] {
  const now = new Date();
  return buckets(r).map(([s, e, label]) => {
    const done = vis(db).filter(t => inRange(t.completedAt, s, e)).length;
    const missed = vis(db).filter(t => !t.completedAt && t.dueDate && new Date(t.dueDate) >= s && new Date(t.dueDate) < e && new Date(t.dueDate) < startOfDay(now)).length;
    return { label, value: done + missed ? Math.round((done / (done + missed)) * 100) : 0 };
  });
}

export function habitCurve(db: DB, r: Range): Point[] {
  return buckets(r).map(([s, e, label]) => {
    let sched = 0, done = 0;
    for (let d = s; d < e && d <= today(); d = addDays(d, 1)) {
      const act = activeOn(db.habits, d);
      sched += act.length;
      done += act.filter(h => isDone(h, dkey(d))).length;
    }
    return { label, value: sched ? Math.round((done / sched) * 100) : 0 };
  });
}

export function focusCurve(db: DB, r: Range): Point[] {
  return buckets(r).map(([s, e, label]) => ({
    label,
    value: db.focus.filter(f => f.kind === 'focus' && f.completed && inRange(f.startedAt, s, e)).reduce((a, f) => a + f.minutes, 0),
  }));
}

/** Karma: 10 per task done, 5 per habit check-in, 1 per 5 focus minutes — earned by doing. */
export function karmaCurve(db: DB, r: Range): Point[] {
  let running = karmaBefore(db, buckets(r)[0][0]);
  return buckets(r).map(([s, e, label]) => {
    running += karmaIn(db, s, e);
    return { label, value: running };
  });
}

function karmaIn(db: DB, s: Date, e: Date): number {
  const tasks = vis(db).filter(t => inRange(t.completedAt, s, e)).length * 10;
  let habits = 0;
  for (const h of db.habits) for (const k of Object.keys(h.logs)) {
    const d = new Date(k + 'T12:00:00');
    if (d >= s && d < e && isDone(h, k)) habits += 5;
  }
  const focus = Math.floor(db.focus.filter(f => f.kind === 'focus' && f.completed && inRange(f.startedAt, s, e)).reduce((a, f) => a + f.minutes, 0) / 5);
  return tasks + habits + focus;
}

function karmaBefore(db: DB, before: Date) { return karmaIn(db, new Date(2000, 0, 1), before); }

export function karmaTotal(db: DB) { return karmaIn(db, new Date(2000, 0, 1), addDays(today(), 1)); }

export function totals(db: DB) {
  const t0 = today(), t1 = addDays(t0, 1);
  const completedToday = vis(db).filter(t => inRange(t.completedAt, t0, t1)).length;
  const focusToday = db.focus.filter(f => f.kind === 'focus' && f.completed && inRange(f.startedAt, t0, t1));
  const act = activeOn(db.habits, t0);
  return {
    tasks: vis(db).length,
    completed: vis(db).filter(t => t.completedAt).length,
    pending: vis(db).filter(t => !t.completedAt).length,
    overdue: vis(db).filter(t => !t.completedAt && t.dueDate && new Date(t.dueDate + 'T23:59:59') < t0).length,
    completedToday,
    pomosToday: focusToday.length,
    focusToday: focusToday.reduce((a, f) => a + f.minutes, 0),
    pomosTotal: db.focus.filter(f => f.kind === 'focus' && f.completed).length,
    focusTotal: db.focus.filter(f => f.kind === 'focus' && f.completed).reduce((a, f) => a + f.minutes, 0),
    habitsToday: act.length,
    habitsDoneToday: act.filter(h => isDone(h, dkey(t0))).length,
    checkins: db.habits.reduce((a, h) => a + Object.keys(h.logs).filter(k => isDone(h, k)).length, 0),
  };
}

export function byPriority(db: DB) {
  const names = ['None', 'Low', 'Medium', 'High'];
  const colors = ['#B2B4A5', '#2F7FA6', '#C9912A', '#C2412D'];
  return [3, 2, 1, 0].map(p => ({
    name: names[p], color: colors[p],
    open: vis(db).filter(t => t.priority === p && !t.completedAt).length,
    done: vis(db).filter(t => t.priority === p && t.completedAt).length,
  }));
}

/** 12 weeks × 7 days of habit-completion share (null = future / no habits). */
export function heatmap(db: DB, weeks = 12, weekStartsOn = 1): (number | null)[][] {
  const w0 = startOfWeek(today(), weekStartsOn);
  return Array.from({ length: weeks }, (_, wi) => {
    const ws = addDays(w0, (wi - weeks + 1) * 7);
    return Array.from({ length: 7 }, (_, i) => {
      const d = addDays(ws, i);
      if (d > today()) return null;
      const act = activeOn(db.habits, d);
      if (!act.length) return null;
      return act.filter(h => isDone(h, dkey(d))).length / act.length;
    });
  });
}

export function insight(db: DB): string {
  const t = totals(db);
  const week = completionCurve(db, 'day').reduce((a, p) => a + p.value, 0);
  const hab = habitCurve(db, 'day');
  const avg = hab.reduce((a, p) => a + p.value, 0) / Math.max(1, hab.length);
  if (week === 0 && t.checkins === 0) return 'A fresh start. Pick one small action and begin.';
  if (avg >= 80) return `Habits at ${Math.round(avg)}% this week. Steady hands, quiet mind.`;
  if (week >= 10) return `${week} tasks done this week. Remember to rest; the work will wait.`;
  if (t.overdue > 3) return `${t.overdue} tasks are overdue. Reschedule kindly, or let some go.`;
  return `${week} tasks and ${Math.round(avg)}% habit consistency this week. Keep showing up.`;
}

import { useSyncExternalStore } from 'react';
import type { Habit } from './types';
import { actions, getDB } from './store';
import { play } from './sound';
import { MILESTONES, activeOn, completedDays, dailyTarget, isDone, streak } from './habits';
import { dkey, today } from './dates';

export interface Celebration { id: number; title: string; message: string; emoji: string; big: boolean; badge?: string }

let current: Celebration | null = null;
const subs = new Set<() => void>();
let n = 0;

export function celebrate(c: Omit<Celebration, 'id'>) {
  const s = getDB().settings;
  play(c.big ? 'success' : 'check');
  if (!s.celebrations) return;
  current = { ...c, id: ++n };
  subs.forEach(f => f());
}

export function dismissCelebration() { current = null; subs.forEach(f => f()); }

export function useCelebration() {
  return useSyncExternalStore(cb => { subs.add(cb); return () => subs.delete(cb); }, () => current);
}

/** Small toasts for task completions etc. */
export interface Toast { id: number; text: string; undo?: () => void }
let toasts: Toast[] = [];
const tsubs = new Set<() => void>();
export function toast(text: string, undo?: () => void) {
  const t = { id: ++n, text, undo };
  toasts = [...toasts, t].slice(-3);
  tsubs.forEach(f => f());
  setTimeout(() => { toasts = toasts.filter(x => x.id !== t.id); tsubs.forEach(f => f()); }, 3200);
}
export function dismissToast(id: number) { toasts = toasts.filter(x => x.id !== id); tsubs.forEach(f => f()); }
export function useToasts() {
  return useSyncExternalStore(cb => { tsubs.add(cb); return () => tsubs.delete(cb); }, () => toasts);
}

/** Toggle (or increment for amount goals) a habit on a day, with sound + celebrations. */
export function checkHabit(h: Habit, key = dkey(today()), mode: 'toggle' | 'increment' = 'toggle') {
  const target = dailyTarget(h);
  const cur = h.logs[key] ?? 0;
  let next: number;
  if (mode === 'increment' && h.goalType === 'amount') next = cur >= target ? 0 : cur + 1;
  else next = cur >= target ? 0 : target;

  actions.setHabitLog(h.id, key, next);
  const updated = getDB().habits.find(x => x.id === h.id)!;

  if (next === 0) { play('uncheck'); return; }
  if (!isDone(updated, key)) { play('tap'); return; }

  // Completed. Goal achieved?
  if (updated.goalDays > 0 && !updated.achievedAt && completedDays(updated) >= updated.goalDays) {
    actions.markAchieved(updated.id, new Date().toISOString());
    celebrate({ title: 'Goal achieved', message: `${updated.name}: ${updated.goalDays} days of showing up. The work was the reward.`, emoji: '🏆', big: true });
    return;
  }
  // Streak milestone?
  const st = streak(updated);
  if (key === dkey(today()) && MILESTONES.includes(st) && getDB().settings.milestones) {
    celebrate({ title: `${st}-day streak`, message: `${updated.name}. Keep the rhythm, let go of the count.`, emoji: '🔥', big: true, badge: String(st) });
    return;
  }
  // All of today's habits done?
  const all = activeOn(getDB().habits, today());
  if (key === dkey(today()) && all.length > 1 && all.every(x => isDone(x, key))) {
    celebrate({ title: 'All habits done', message: 'Every intention honoured today.', emoji: '✨', big: false });
    return;
  }
  play('check');
}

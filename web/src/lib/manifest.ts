import type { Manifestation, ManifestCategory, ManifestTracking } from './types';
import { addDays, diffDays, dkey, parseKey, today } from './dates';

export const CATEGORIES: { id: ManifestCategory; name: string; emoji: string; color: string }[] = [
  { id: 'fitness', name: 'Fitness', emoji: '🏃', color: '#F2711C' },
  { id: 'health', name: 'Health', emoji: '❤️', color: '#E5484D' },
  { id: 'learning', name: 'Learning', emoji: '📚', color: '#4772FA' },
  { id: 'career', name: 'Career', emoji: '💼', color: '#6366F1' },
  { id: 'finance', name: 'Finance', emoji: '💰', color: '#22A35A' },
  { id: 'growth', name: 'Personal Growth', emoji: '🌱', color: '#8B5CF6' },
  { id: 'lifestyle', name: 'Lifestyle', emoji: '☀️', color: '#F5A524' },
  { id: 'relationships', name: 'Relationships', emoji: '🤝', color: '#EC4899' },
  { id: 'creativity', name: 'Creativity', emoji: '🎨', color: '#0EA5E9' },
  { id: 'other', name: 'Other', emoji: '✨', color: '#64748B' },
];
export const cat = (id: ManifestCategory) => CATEGORIES.find(c => c.id === id) ?? CATEGORIES[CATEGORIES.length - 1];

export const TRACKING: { id: ManifestTracking; name: string; help: string }[] = [
  { id: 'amount', name: 'Amount', help: 'Log progress toward a number, like kilograms or rupees.' },
  { id: 'milestones', name: 'Milestones', help: 'Break the goal into steps and tick them off, like each book.' },
  { id: 'days', name: 'Days', help: 'Check in on the days you show up, like 30 days of meditation.' },
];

export interface Template { id: string; example: string; title: string; category: ManifestCategory; tracking: ManifestTracking; target: number; unit: string; days: number; affirmation: string; milestones?: string[] }

export const TEMPLATES: Template[] = [
  { id: 'weight', example: 'Lose 20 kg in 3 months', title: 'Lose 20 kg', category: 'fitness', tracking: 'amount', target: 20, unit: 'kg', days: 90, affirmation: 'My body gets stronger with every choice I make.' },
  { id: 'books', example: 'Read 10 books in 2 months', title: 'Read 10 books', category: 'learning', tracking: 'milestones', target: 10, unit: 'books', days: 60, affirmation: 'I am a reader. I make time for what feeds my mind.', milestones: Array.from({ length: 10 }, (_, i) => `Book ${i + 1}`) },
  { id: 'swift', example: 'Learn Swift and ship an iOS app in 90 days', title: 'Learn Swift and ship an iOS app', category: 'learning', tracking: 'milestones', target: 5, unit: '', days: 90, affirmation: 'I build things that help people.', milestones: ['Swift basics', 'SwiftUI layouts', 'Data with SwiftData', 'Build the app', 'Publish to TestFlight'] },
  { id: 'meditate', example: 'Meditate every day for 30 days', title: 'Meditate every day', category: 'growth', tracking: 'days', target: 30, unit: 'days', days: 30, affirmation: 'I return to my breath. I am calm and present.' },
  { id: 'portfolio', example: 'Launch a portfolio in 45 days', title: 'Launch my portfolio', category: 'career', tracking: 'milestones', target: 5, unit: '', days: 45, affirmation: 'My work deserves to be seen.', milestones: ['Pick 3 case studies', 'Write the stories', 'Design the site', 'Build it', 'Launch and share'] },
  { id: 'save', example: 'Save ₹1,00,000 in 6 months', title: 'Save ₹1,00,000', category: 'finance', tracking: 'amount', target: 100000, unit: '₹', days: 180, affirmation: 'I spend with intention and save with ease.' },
];

const dayOf = (iso: string) => dkey(new Date(iso));

/** Days on which there was any progress. */
export function activeDays(m: Manifestation): Set<string> {
  const s = new Set(m.logs.map(l => dayOf(l.date)));
  for (const ms of m.milestones) if (ms.done && ms.doneAt) s.add(dayOf(ms.doneAt));
  return s;
}

export function current(m: Manifestation): number {
  if (m.tracking === 'amount') return m.baseline + m.logs.reduce((a, l) => a + l.amount, 0);
  if (m.tracking === 'milestones') return m.milestones.filter(x => x.done).length;
  return m.baseline + activeDays(m).size;
}
export function target(m: Manifestation): number {
  return m.tracking === 'milestones' ? Math.max(1, m.milestones.length) : Math.max(0.0001, m.target);
}
export function progress(m: Manifestation): number {
  if (m.status === 'completed') return 1;
  if (m.tracking === 'milestones' && m.milestones.length === 0) return 0;
  return Math.max(0, Math.min(1, current(m) / target(m)));
}
export const percent = (m: Manifestation) => Math.floor(progress(m) * 100);

export function streak(m: Manifestation): number {
  const days = activeDays(m);
  let d = today();
  if (!days.has(dkey(d))) d = addDays(d, -1);
  let n = 0;
  while (days.has(dkey(d))) { n++; d = addDays(d, -1); }
  return n;
}
export function bestStreak(m: Manifestation): number {
  const days = [...activeDays(m)].sort();
  let best = 0, run = 0, prev: string | null = null;
  for (const k of days) {
    run = prev && diffDays(parseKey(k), parseKey(prev)) === 1 ? run + 1 : 1;
    best = Math.max(best, run); prev = k;
  }
  return best;
}
export const didToday = (m: Manifestation) => activeDays(m).has(dkey(today()));

export function daysLeft(m: Manifestation): number | null {
  return m.deadline ? diffDays(parseKey(m.deadline), today()) : null;
}
export function elapsed(m: Manifestation): number | null {
  if (!m.deadline) return null;
  const total = Math.max(1, diffDays(parseKey(m.deadline), parseKey(m.startDate)));
  return Math.max(0, Math.min(1, diffDays(today(), parseKey(m.startDate)) / total));
}

export type Pace = 'done' | 'noDeadline' | 'notStarted' | 'ahead' | 'onTrack' | 'behind' | 'dueToday' | 'overdue' | 'paused';
export const PACE: Record<Pace, { label: string; tone: 'good' | 'warn' | 'bad' | 'muted' }> = {
  done: { label: 'Achieved', tone: 'good' }, noDeadline: { label: 'No deadline', tone: 'muted' }, notStarted: { label: 'Starts soon', tone: 'muted' },
  ahead: { label: 'Ahead', tone: 'good' }, onTrack: { label: 'On track', tone: 'good' }, behind: { label: 'Needs attention', tone: 'warn' },
  dueToday: { label: 'Due today', tone: 'warn' }, overdue: { label: 'Past deadline', tone: 'bad' }, paused: { label: 'Paused', tone: 'muted' },
};
export function pace(m: Manifestation): Pace {
  if (m.status === 'completed' || progress(m) >= 1) return 'done';
  if (m.status === 'paused') return 'paused';
  const left = daysLeft(m), el = elapsed(m);
  if (left === null || el === null) return 'noDeadline';
  if (today() < parseKey(m.startDate)) return 'notStarted';
  if (left < 0) return 'overdue';
  if (left === 0) return 'dueToday';
  const p = progress(m);
  if (p >= el + 0.1) return 'ahead';
  if (p >= el - 0.1) return 'onTrack';
  return 'behind';
}
export function neededPerDay(m: Manifestation): number | null {
  const left = daysLeft(m);
  if (m.tracking === 'milestones' || left === null || left <= 0) return null;
  const rem = target(m) - current(m);
  return rem > 0 ? rem / left : null;
}
export const fmtNum = (v: number) => (Number.isInteger(v) ? v.toLocaleString() : v.toFixed(1));
export function progressText(m: Manifestation): string {
  const unit = m.tracking === 'days' ? 'days' : m.tracking === 'milestones' ? 'steps' : m.unit;
  return `${fmtNum(current(m))} / ${fmtNum(target(m))}${unit ? ' ' + unit : ''}`;
}
export function daysLeftText(n: number): string {
  return n > 1 ? `${n} days left` : n === 1 ? '1 day left' : n === 0 ? 'Due today' : n === -1 ? '1 day past' : `${-n} days past`;
}
/** Cumulative value per day with progress, for the history chart. */
export function cumulative(m: Manifestation): { label: string; value: number }[] {
  const events = new Map<string, number>();
  if (m.tracking === 'amount') for (const l of m.logs) events.set(dayOf(l.date), (events.get(dayOf(l.date)) ?? 0) + l.amount);
  else for (const d of activeDays(m)) events.set(d, 1);
  if (m.tracking === 'milestones') { events.clear(); for (const ms of m.milestones) if (ms.done && ms.doneAt) events.set(dayOf(ms.doneAt), (events.get(dayOf(ms.doneAt)) ?? 0) + 1); }
  let run = m.tracking === 'milestones' ? 0 : m.baseline;
  const pts = [{ label: parseKey(m.startDate).toLocaleDateString(undefined, { day: 'numeric', month: 'short' }), value: run }];
  for (const k of [...events.keys()].sort()) {
    run += events.get(k)!;
    pts.push({ label: parseKey(k).toLocaleDateString(undefined, { day: 'numeric', month: 'short' }), value: Math.round(run * 10) / 10 });
  }
  return pts;
}

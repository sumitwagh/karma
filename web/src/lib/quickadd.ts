import type { Priority } from './types';
import { addDays, dkey, today } from './dates';

export interface Parsed { title: string; priority?: Priority; dueDate?: string; dueTime?: string; tags: string[] }

const WEEKDAYS = ['sunday', 'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday'];

/** Understands "!high/!med/!low", "#tag", "today", "tomorrow", weekday names, "in 3 days", "9am", "14:30". */
export function parseQuickAdd(input: string): Parsed {
  let s = ` ${input} `;
  const out: Parsed = { title: '', tags: [] };

  const pri: [RegExp, Priority][] = [[/\s!(high|h|3)\b/i, 3], [/\s!(medium|med|m|2)\b/i, 2], [/\s!(low|l|1)\b/i, 1]];
  for (const [re, p] of pri) if (re.test(s)) { out.priority = p; s = s.replace(re, ' '); break; }

  s = s.replace(/\s#([\p{L}\d_-]+)/gu, (_, t: string) => { out.tags.push(t); return ' '; });

  const t = today();
  const dateRules: [RegExp, (m: RegExpMatchArray) => Date][] = [
    [/\s(today|tod)\b/i, () => t],
    [/\s(tomorrow|tmr|tmrw)\b/i, () => addDays(t, 1)],
    [/\sin (\d+) days?\b/i, m => addDays(t, Number(m[1]))],
    [/\snext week\b/i, () => addDays(t, 7)],
    [new RegExp(`\\s(${WEEKDAYS.join('|')}|mon|tue|wed|thu|fri|sat|sun)\\b`, 'i'), m => {
      const name = m[1].toLowerCase();
      const idx = WEEKDAYS.findIndex(w => w.startsWith(name.slice(0, 3)));
      const diff = (idx - t.getDay() + 7) % 7 || 7;
      return addDays(t, diff);
    }],
  ];
  for (const [re, f] of dateRules) {
    const m = s.match(re);
    if (m) { out.dueDate = dkey(f(m)); s = s.replace(re, ' '); break; }
  }

  const time = s.match(/\s(?:at\s)?(\d{1,2})(?::(\d{2}))?\s?(am|pm)\b/i) ?? s.match(/\s(?:at\s)?(\d{1,2}):(\d{2})\b/);
  if (time) {
    let h = Number(time[1]);
    const min = Number(time[2] ?? 0);
    const ap = time[3]?.toLowerCase();
    if (ap === 'pm' && h < 12) h += 12;
    if (ap === 'am' && h === 12) h = 0;
    if (h < 24 && min < 60) {
      out.dueTime = `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')}`;
      out.dueDate ??= dkey(t);
      s = s.replace(time[0], ' ');
    }
  }

  out.title = s.replace(/\s+/g, ' ').trim();
  return out;
}

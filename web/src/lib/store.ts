import { useSyncExternalStore } from 'react';
import type { DB, Habit, Task, Settings } from './types';
import { addDays, dkey, today, uid } from './dates';

const KEY = 'karma.db.v1';

export const defaultSettings: Settings = {
  theme: 'system', sound: true, celebrations: true, milestones: true,
  focusMinutes: 25, shortBreak: 5, longBreak: 15, longBreakEvery: 4, autoStartBreaks: false,
  taskSort: 'date', weekStartsOn: 1, name: '', onboarded: false,
};

export function newTask(p: Partial<Task> = {}): Task {
  return {
    id: uid(), title: '', notes: '', priority: 0, when: 'inbox', dueDate: null, dueTime: null,
    tags: [], checklist: [], listId: null, completedAt: null, createdAt: new Date().toISOString(),
    order: Date.now(), ...p,
  };
}

export function newHabit(p: Partial<Habit> = {}): Habit {
  return {
    id: uid(), name: '', description: '', icon: '🌱', color: '#22C55E', frequency: 'daily',
    weekdays: [1, 2, 3, 4, 5], timesPerWeek: 3, goalType: 'all', target: 1, unit: '',
    startDate: dkey(today()), endDate: null, goalDays: 0, archived: false,
    createdAt: new Date().toISOString(), achievedAt: null, order: Date.now(), logs: {}, notes: {}, ...p,
  };
}

function seed(): DB {
  const t = today();
  const k = (n: number) => dkey(addDays(t, n));
  const logs = (pattern: number[], count = 1) =>
    Object.fromEntries(pattern.map(n => [k(-n), count]));
  return {
    version: 1,
    lists: [
      { id: 'personal', name: 'Personal', color: '#6366F1', icon: '🏠' },
      { id: 'work', name: 'Work', color: '#F97316', icon: '💼' },
    ],
    tasks: [
      newTask({ title: 'Plan the week ahead', when: 'anytime', dueDate: k(0), priority: 3, listId: 'personal' }),
      newTask({ title: 'Reply to design feedback', when: 'anytime', dueDate: k(0), dueTime: '15:00', priority: 2, listId: 'work' }),
      newTask({ title: 'Book dentist appointment', when: 'anytime', dueDate: k(2), priority: 1, listId: 'personal' }),
      newTask({ title: 'Read one chapter', when: 'inbox', tags: ['reading'] }),
      newTask({ title: 'Learn a new song on guitar', when: 'someday' }),
      newTask({ title: 'Prepare quarterly review', when: 'anytime', dueDate: k(5), priority: 2, listId: 'work',
        checklist: [{ id: uid(), title: 'Collect numbers', done: true }, { id: uid(), title: 'Draft slides', done: false }] }),
      newTask({ title: 'Morning pages', when: 'anytime', completedAt: addDays(t, -1).toISOString(), dueDate: k(-1) }),
    ],
    habits: [
      newHabit({ name: 'Meditate', description: '10 quiet minutes', icon: '🧘', color: '#8B5CF6',
        startDate: k(-20), logs: logs([1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 14, 15]), goalDays: 21 }),
      newHabit({ name: 'Drink water', icon: '💧', color: '#0EA5E9', goalType: 'amount', target: 8, unit: 'glasses',
        startDate: k(-14), logs: { ...logs([1, 2, 3, 5, 6, 7, 9], 8), [k(0)]: 3 } }),
      newHabit({ name: 'Walk', description: '30 minutes outside', icon: '🚶', color: '#22C55E', frequency: 'specificDays',
        weekdays: [1, 2, 3, 4, 5], startDate: k(-21), logs: logs([1, 2, 3, 4, 7, 8, 9, 10, 11]) }),
      newHabit({ name: 'Read', icon: '📖', color: '#F59E0B', startDate: k(-10), goalDays: 30, logs: logs([0, 1, 2, 4, 5, 6]) }),
    ],
    focus: [
      { id: uid(), startedAt: addDays(t, -1).toISOString(), minutes: 25, kind: 'focus', completed: true, taskId: null },
      { id: uid(), startedAt: addDays(t, -2).toISOString(), minutes: 25, kind: 'focus', completed: true, taskId: null },
      { id: uid(), startedAt: addDays(t, -2).toISOString(), minutes: 25, kind: 'focus', completed: true, taskId: null },
    ],
    countdowns: [],
    settings: { ...defaultSettings },
  };
}

function load(): DB {
  try {
    const raw = localStorage.getItem(KEY);
    if (raw) {
      const db = JSON.parse(raw) as DB;
      db.settings = { ...defaultSettings, ...db.settings };
      db.countdowns ??= [];
      db.lists ??= [];
      return db;
    }
  } catch { /* fall through to seed */ }
  return seed();
}

let db: DB = load();
const listeners = new Set<() => void>();

function persist() {
  try { localStorage.setItem(KEY, JSON.stringify(db)); } catch { /* storage full or blocked */ }
}

export function getDB(): DB { return db; }

/** Immutable update: pass a function that returns the next DB. */
export function update(fn: (d: DB) => DB) {
  db = fn(db);
  persist();
  listeners.forEach(l => l());
}

export function useDB<T>(select: (d: DB) => T): T {
  return useSyncExternalStore(
    cb => { listeners.add(cb); return () => listeners.delete(cb); },
    () => select(db),
  );
}

// Keep tabs in sync.
if (typeof window !== 'undefined') {
  window.addEventListener('storage', e => {
    if (e.key === KEY && e.newValue) { db = JSON.parse(e.newValue); listeners.forEach(l => l()); }
  });
}

// ——— Actions ———
export const actions = {
  addTask(p: Partial<Task>) { const t = newTask(p); update(d => ({ ...d, tasks: [...d.tasks, t] })); return t; },
  updateTask(id: string, p: Partial<Task>) { update(d => ({ ...d, tasks: d.tasks.map(t => t.id === id ? { ...t, ...p } : t) })); },
  deleteTask(id: string) { update(d => ({ ...d, tasks: d.tasks.filter(t => t.id !== id) })); },
  toggleTask(id: string) {
    update(d => ({ ...d, tasks: d.tasks.map(t => t.id === id ? { ...t, completedAt: t.completedAt ? null : new Date().toISOString() } : t) }));
  },
  addList(name: string, color: string) {
    const l = { id: uid(), name, color, icon: '•' };
    update(d => ({ ...d, lists: [...d.lists, l] }));
    return l;
  },
  deleteList(id: string) {
    update(d => ({ ...d, lists: d.lists.filter(l => l.id !== id), tasks: d.tasks.map(t => t.listId === id ? { ...t, listId: null } : t) }));
  },
  saveHabit(h: Habit) {
    update(d => ({ ...d, habits: d.habits.some(x => x.id === h.id) ? d.habits.map(x => x.id === h.id ? h : x) : [...d.habits, h] }));
  },
  deleteHabit(id: string) { update(d => ({ ...d, habits: d.habits.filter(h => h.id !== id) })); },
  setHabitLog(id: string, key: string, count: number) {
    update(d => ({
      ...d,
      habits: d.habits.map(h => {
        if (h.id !== id) return h;
        const logs = { ...h.logs };
        if (count <= 0) delete logs[key]; else logs[key] = count;
        return { ...h, logs };
      }),
    }));
  },
  setHabitNote(id: string, key: string, note: string) {
    update(d => ({ ...d, habits: d.habits.map(h => h.id === id ? { ...h, notes: { ...h.notes, [key]: note } } : h) }));
  },
  markAchieved(id: string, when: string | null) {
    update(d => ({ ...d, habits: d.habits.map(h => h.id === id ? { ...h, achievedAt: when } : h) }));
  },
  addFocus(minutes: number, kind: 'focus' | 'break', completed: boolean, taskId: string | null) {
    update(d => ({ ...d, focus: [...d.focus, { id: uid(), startedAt: new Date().toISOString(), minutes, kind, completed, taskId }] }));
  },
  addCountdown(title: string, date: string, color: string) {
    update(d => ({ ...d, countdowns: [...d.countdowns, { id: uid(), title, date, color }] }));
  },
  deleteCountdown(id: string) { update(d => ({ ...d, countdowns: d.countdowns.filter(c => c.id !== id) })); },
  setSettings(p: Partial<Settings>) { update(d => ({ ...d, settings: { ...d.settings, ...p } })); },
  resetAll() { update(() => ({ ...seed(), tasks: [], habits: [], focus: [], lists: [], settings: { ...db.settings } })); },
  loadSample() { update(d => { const s = seed(); return { ...s, settings: d.settings }; }); },
  exportJSON(): string { return JSON.stringify(db, null, 2); },
  importJSON(text: string) {
    const next = JSON.parse(text) as DB;
    if (!Array.isArray(next.tasks) || !Array.isArray(next.habits)) throw new Error('Not a Karma backup');
    update(() => ({ ...next, settings: { ...defaultSettings, ...next.settings } }));
  },
};

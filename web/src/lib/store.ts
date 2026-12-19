import { useSyncExternalStore } from 'react';
import type { Book, DB, Habit, Task, Settings, Manifestation, VisionImage } from './types';
import { addDays, dkey, today, uid } from './dates';

const KEY = 'karma.db.v1';

export const defaultSettings: Settings = {
  theme: 'system', sound: true, celebrations: true, milestones: true,
  focusMinutes: 25, shortBreak: 5, longBreak: 15, longBreakEvery: 4, autoStartBreaks: false,
  taskSort: 'date', weekStartsOn: 1, name: '', onboarded: false,
  badge: true, manifestLock: false, manifestAutoLock: 1,
  lockCheck: '', lockHint: '', lockAfter: 5,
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

export function newManifestation(p: Partial<Manifestation> = {}): Manifestation {
  return {
    id: uid(), title: '', details: '', category: 'growth', tracking: 'amount', status: 'inProgress', target: 10, baseline: 0, unit: '',
    startDate: dkey(today()), deadline: dkey(addDays(today(), 30)), affirmation: '', milestones: [], logs: [], notes: [],
    createdAt: new Date().toISOString(), completedAt: null, celebrated: 0, order: Date.now(), ...p,
  };
}

export function newBook(p: Partial<Book> = {}): Book {
  return {
    id: uid(), title: '', author: '', status: 'want', coverUrl: null, coverId: null, coverPath: null,
    totalPages: 0, currentPage: 0, percent: 0, startedAt: null, finishedAt: null, rating: 0, notes: '',
    createdAt: new Date().toISOString(), order: Date.now(), ...p,
  };
}

export function sampleManifestations(): Manifestation[] {
  const t = today();
  const at = (n: number) => { const d = addDays(t, n); d.setHours(10); return d.toISOString(); };
  const k = (n: number) => dkey(addDays(t, n));
  const books = ['Atomic Habits', 'Deep Work', 'The Psychology of Money', 'Ikigai', 'Show Your Work!', 'Make Time', 'Essentialism', 'The Gita for Daily Living', 'Range', 'Four Thousand Weeks'];
  return [
    newManifestation({ title: 'Lose 20 kg', category: 'fitness', tracking: 'amount', target: 20, unit: 'kg', startDate: k(-34), deadline: k(56), order: 1,
      affirmation: 'My body gets stronger with every choice I make.',
      logs: ([[-33, 1.2], [-26, 0.8], [-19, 1.5], [-12, 0.9], [-5, 1.1], [-2, 0.6], [-1, 0.4], [0, 0.5]] as const).map(([n, a]) => ({ id: uid(), date: at(n), amount: a, note: '' })) }),
    newManifestation({ title: 'Read 10 books', category: 'learning', tracking: 'milestones', target: 10, unit: 'books', startDate: k(-21), deadline: k(39), order: 2,
      affirmation: 'I am a reader. I make time for what feeds my mind.',
      milestones: books.map((b, i) => ({ id: uid(), title: b, done: i < 4, doneAt: i < 4 ? at(-18 + i * 5) : null })) }),
    newManifestation({ title: 'Meditate every day for 30 days', category: 'growth', tracking: 'days', target: 30, unit: 'days', startDate: k(-11), deadline: k(19), order: 3,
      affirmation: 'I return to my breath. I am calm and present.',
      logs: [-11, -10, -9, -7, -6, -5, -4, -3, -2, -1].map(n => ({ id: uid(), date: at(n), amount: 1, note: '' })),
      notes: [{ id: uid(), text: 'A calmer mind makes me kinder at home and sharper at work.', kind: 'reason', createdAt: at(-11) }] }),
    newManifestation({ title: 'Launch my portfolio', category: 'career', tracking: 'milestones', target: 5, startDate: k(-5), deadline: k(40), order: 4,
      affirmation: 'My work deserves to be seen.',
      milestones: ['Pick 3 case studies', 'Write the stories', 'Design the site', 'Build it', 'Launch and share'].map((m, i) => ({ id: uid(), title: m, done: i === 0, doneAt: i === 0 ? at(-2) : null })) }),
  ];
}

function seed(): DB {
  const t = today();
  const k = (n: number) => dkey(addDays(t, n));
  const logs = (pattern: number[], count = 1) =>
    Object.fromEntries(pattern.map(n => [k(-n), count]));
  return {
    version: 1,
    lists: [
      { id: 'personal', name: 'Personal', color: '#4A6B12', icon: '🏠' },
      { id: 'work', name: 'Work', color: '#B5652B', icon: '💼' },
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
      newHabit({ name: 'Meditate', description: '10 quiet minutes', icon: '🧘', color: '#7E5BA6',
        startDate: k(-20), logs: logs([1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 14, 15]), goalDays: 21 }),
      newHabit({ name: 'Drink water', icon: '💧', color: '#2F7FA6', goalType: 'amount', target: 8, unit: 'glasses',
        startDate: k(-14), logs: { ...logs([1, 2, 3, 5, 6, 7, 9], 8), [k(0)]: 3 } }),
      newHabit({ name: 'Walk', description: '30 minutes outside', icon: '🚶', color: '#22C55E', frequency: 'specificDays',
        weekdays: [1, 2, 3, 4, 5], startDate: k(-21), logs: logs([1, 2, 3, 4, 7, 8, 9, 10, 11]) }),
      newHabit({ name: 'Read', icon: '📖', color: '#C9912A', startDate: k(-10), goalDays: 30, logs: logs([0, 1, 2, 4, 5, 6]) }),
    ],
    focus: [
      { id: uid(), startedAt: addDays(t, -1).toISOString(), minutes: 25, kind: 'focus', completed: true, taskId: null },
      { id: uid(), startedAt: addDays(t, -2).toISOString(), minutes: 25, kind: 'focus', completed: true, taskId: null },
      { id: uid(), startedAt: addDays(t, -2).toISOString(), minutes: 25, kind: 'focus', completed: true, taskId: null },
    ],
    countdowns: [],
    manifestations: sampleManifestations(),
    images: [],
    books: [
      newBook({ title: 'Atomic Habits', author: 'James Clear', status: 'reading', totalPages: 320, currentPage: 132, startedAt: k(-9), order: 1 }),
      newBook({ title: 'Deep Work', author: 'Cal Newport', status: 'want', totalPages: 296, order: 2 }),
      newBook({ title: 'The Psychology of Money', author: 'Morgan Housel', status: 'done', totalPages: 256, currentPage: 256, startedAt: k(-40), finishedAt: k(-18), rating: 5, order: 3 }),
    ],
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
      db.manifestations ??= [];
      db.images ??= [];
      db.books ??= [];
      // Locked: goals and their pictures live only in the encrypted vault until unlocked.
      if (db.settings.manifestLock) { db.manifestations = []; db.images = []; }
      return db;
    }
  } catch { /* fall through to seed */ }
  return seed();
}

let db: DB = load();
const listeners = new Set<() => void>();

let persistHook: ((d: DB) => void) | null = null;
export function setPersistHook(fn: (d: DB) => void) { persistHook = fn; }

/**
 * Turns tasks into the form that may be stored or sent anywhere: locked tasks become their
 * encrypted form (see lockbox.ts). Set by the lockbox; identity until then.
 */
let storeTasks: (tasks: Task[]) => Task[] = t => t;
export function setTaskStoreTransform(fn: (tasks: Task[]) => Task[]) { storeTasks = fn; }

/** The data as it may leave memory: no plain-text locked tasks, no unlocked Manifest goals. */
export function storedForm(d: DB = db): DB {
  const out = { ...d, tasks: storeTasks(d.tasks) };
  return d.settings.manifestLock ? { ...out, manifestations: [], images: [] } : out;
}

function persist() {
  try { localStorage.setItem(KEY, JSON.stringify(storedForm(db))); } catch { /* storage full or blocked */ }
  persistHook?.(db);
}

export function getDB(): DB { return db; }

/** Immutable update: pass a function that returns the next DB. */
export function update(fn: (d: DB) => DB) {
  db = fn(db);
  persist();
  listeners.forEach(l => l());
}

/** Called after every change to the data, from this tab or another one. */
export function subscribe(cb: () => void) { listeners.add(cb); return () => { listeners.delete(cb); }; }

/** An empty store for a fresh account or after signing out. Display settings are kept. */
export function emptyDB(settings: Settings = db.settings): DB {
  return { version: 1, tasks: [], lists: [], habits: [], focus: [], countdowns: [], manifestations: [], images: [], books: [], settings: { ...settings, onboarded: true } };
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
    if (e.key === KEY && e.newValue) {
      const next = JSON.parse(e.newValue) as DB;
      next.images ??= []; next.books ??= [];
      // Another tab never sees decrypted goals; keep ours if we're unlocked. Locked tasks arrive
      // encrypted; the lockbox opens them again if this tab is unlocked.
      const locked = next.settings.manifestLock;
      db = { ...next, manifestations: locked ? db.manifestations : (next.manifestations ?? []), images: locked ? db.images : next.images };
      listeners.forEach(l => l());
    }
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
  /** A locked list can only be deleted while unlocked (its tasks become ordinary tasks again). */
  deleteList(id: string) {
    update(d => ({ ...d, lists: d.lists.filter(l => l.id !== id), tasks: d.tasks.map(t => t.listId === id ? { ...t, listId: null } : t) }));
  },
  updateList(id: string, p: Partial<DB['lists'][number]>) { update(d => ({ ...d, lists: d.lists.map(l => l.id === id ? { ...l, ...p } : l) })); },
  saveBook(b: Book) { update(d => ({ ...d, books: d.books.some(x => x.id === b.id) ? d.books.map(x => x.id === b.id ? b : x) : [...d.books, b] })); },
  patchBook(id: string, p: Partial<Book>) { update(d => ({ ...d, books: d.books.map(b => b.id === id ? { ...b, ...p } : b) })); },
  deleteBook(id: string) { update(d => ({ ...d, books: d.books.filter(b => b.id !== id) })); },
  addImage(img: VisionImage) { update(d => ({ ...d, images: [...d.images, img] })); },
  patchImage(id: string, p: Partial<VisionImage>) { update(d => ({ ...d, images: d.images.map(i => i.id === id ? { ...i, ...p } : i) })); },
  deleteImage(id: string) { update(d => ({ ...d, images: d.images.filter(i => i.id !== id) })); },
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
  saveManifest(m: Manifestation) {
    update(d => ({ ...d, manifestations: d.manifestations.some(x => x.id === m.id) ? d.manifestations.map(x => x.id === m.id ? m : x) : [...d.manifestations, m] }));
  },
  patchManifest(id: string, fn: (m: Manifestation) => Manifestation) {
    update(d => ({ ...d, manifestations: d.manifestations.map(m => m.id === id ? fn(m) : m) }));
  },
  deleteManifest(id: string) {
    // The goal's pictures stay on the board, no longer tied to a goal.
    update(d => ({ ...d, manifestations: d.manifestations.filter(m => m.id !== id), images: d.images.map(i => i.manifestationId === id ? { ...i, manifestationId: null } : i) }));
  },
  setSettings(p: Partial<Settings>) { update(d => ({ ...d, settings: { ...d.settings, ...p } })); },
  resetAll() { update(() => ({ ...seed(), tasks: [], habits: [], focus: [], lists: [], manifestations: [], images: [], books: [], settings: { ...db.settings } })); },
  loadSample() { update(d => { const s = seed(); return { ...s, settings: d.settings }; }); },
  /** Locked tasks stay encrypted in the backup; pictures are listed but not included. */
  exportJSON(): string { const out = storedForm(db); return JSON.stringify({ ...out, manifestations: db.manifestations, images: db.images }, null, 2); },
  importJSON(text: string) {
    const next = JSON.parse(text) as DB;
    if (!Array.isArray(next.tasks) || !Array.isArray(next.habits)) throw new Error('Not a Karma backup');
    update(d => ({ ...next, manifestations: next.manifestations ?? [], images: (next.images ?? []).filter(i => i.path), books: next.books ?? [],
      settings: { ...defaultSettings, ...next.settings, manifestLock: d.settings.manifestLock, lockCheck: d.settings.lockCheck || next.settings?.lockCheck || '' } }));
  },
};

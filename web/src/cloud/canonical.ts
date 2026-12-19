import type { Book, ChecklistItem, Countdown, DB, FocusSession, Habit, Manifestation, Settings, Task, TaskList, VisionImage } from '../lib/types';

/**
 * The shared record format (see docs/SYNC.md). The web, iPhone and Mac apps each turn their
 * own data into these records and back. A platform only writes the fields it knows; the
 * server merges payloads, so fields owned by another platform (e.g. a task's reminder,
 * which the web doesn't have) are never erased by an edit here.
 */
export type Entity =
  | 'settings' | 'tag' | 'list' | 'section' | 'task' | 'checklist_item'
  | 'habit' | 'habit_log' | 'focus_session' | 'countdown'
  | 'manifestation' | 'manifest_milestone' | 'manifest_entry' | 'manifest_note' | 'manifest_image'
  | 'book';

export type Payload = Record<string, unknown>;
export interface Rec { entity: Entity; id: string; payload: Payload }

/** A record as stored on the server. */
export interface Row extends Rec { deleted: boolean; client_ts: string; updated_at: string; device_id?: string | null }

export const keyOf = (entity: Entity, id: string) => `${entity}/${id}`;
export const splitKey = (k: string): [Entity, string] => {
  const i = k.indexOf('/');
  return [k.slice(0, i) as Entity, k.slice(i + 1)];
};

/** Child records and the field that names their parent. */
export const PARENT: Partial<Record<Entity, { parent: Entity; field: string }>> = {
  checklist_item: { parent: 'task', field: 'taskId' },
  habit_log: { parent: 'habit', field: 'habitId' },
  manifest_milestone: { parent: 'manifestation', field: 'manifestationId' },
  manifest_entry: { parent: 'manifestation', field: 'manifestationId' },
  manifest_note: { parent: 'manifestation', field: 'manifestationId' },
};

export const MANIFEST_ENTITIES: Entity[] = ['manifestation', 'manifest_milestone', 'manifest_entry', 'manifest_note', 'manifest_image'];

/** Parents before children, so a batch can be applied in one pass. */
export const ENTITY_ORDER: Entity[] = [
  'settings', 'tag', 'list', 'section', 'task', 'checklist_item', 'habit', 'habit_log',
  'focus_session', 'countdown', 'manifestation', 'manifest_milestone', 'manifest_entry', 'manifest_note',
  'manifest_image', 'book',
];

/** Setting keys that follow the account across devices. Appearance-only or device-only keys stay local. */
const SYNCED_SETTINGS = [
  'theme', 'sound', 'celebrations', 'milestones', 'focusMinutes', 'shortBreak', 'longBreak',
  'longBreakEvery', 'autoStartBreaks', 'taskSort', 'weekStartsOn', 'badge', 'name',
  'lockCheck', 'lockHint',
] as const satisfies readonly (keyof Settings)[];

// ——— Small converters ———

/** Colours travel as 6-digit uppercase hex without '#'. */
export const toHex = (c: string | undefined | null) => {
  const m = /^#?([0-9a-f]{6})$/i.exec((c ?? '').trim());
  return m ? m[1].toUpperCase() : (c ?? '').replace('#', '');
};
const fromHex = (h: unknown, fallback: string) => {
  const s = typeof h === 'string' ? h : '';
  return /^[0-9a-f]{6}$/i.test(s) ? `#${s.toUpperCase()}` : fallback;
};
const str = (v: unknown, d = '') => (typeof v === 'string' ? v : d);
const num = (v: unknown, d = 0) => (typeof v === 'number' && Number.isFinite(v) ? v : d);
const bool = (v: unknown, d = false) => (typeof v === 'boolean' ? v : d);
const strOrNull = (v: unknown) => (typeof v === 'string' && v ? v : null);

/** SF Symbol names used by the Apple apps ↔ the emoji the web shows. */
export const ICON_EMOJI: Record<string, string> = {
  'drop.fill': '💧', 'book.fill': '📖', 'figure.walk': '🚶', 'figure.run': '🏃', 'moon.fill': '🌙',
  'heart.fill': '❤️', 'leaf.fill': '🌱', 'brain.head.profile': '🧠', 'figure.mind.and.body': '🧘',
  'dumbbell.fill': '🏋️', 'bed.double.fill': '🛏️', 'pencil': '✏️', 'music.note': '🎵', 'sun.max.fill': '☀️',
  'cup.and.saucer.fill': '☕', 'fork.knife': '🍽️', 'pills.fill': '💊', 'dollarsign.circle.fill': '💰',
  'indianrupeesign.circle.fill': '💰', 'iphone.slash': '📵', 'flame.fill': '🔥', 'star.fill': '⭐',
  'checkmark.circle.fill': '✅', 'sparkles': '✨', 'paintpalette.fill': '🎨', 'briefcase.fill': '💼',
  'person.2.fill': '👥', 'bicycle': '🚴', 'figure.yoga': '🧘', 'carrot.fill': '🥕', 'globe': '🌍',
  'graduationcap.fill': '🎓', 'house.fill': '🏠', 'tree.fill': '🌳', 'camera.fill': '📷',
};
const EMOJI_ICON: Record<string, string> = Object.fromEntries(
  Object.entries(ICON_EMOJI).reverse().map(([sf, e]) => [e, sf]),
);

// ——— Web data → records ———

export interface ProjectOptions {
  /** Known tags: lower-cased name → record id. New names get an id added here. */
  tagIds: Record<string, string>;
  /** Tag names by id (for tags that exist on the server but no task here uses yet). */
  tagNames: Record<string, string>;
  includeManifest: boolean;
  newId: () => string;
  /** Locked tasks → their encrypted form (lockbox.storeForm). */
  storeTasks?: (tasks: Task[]) => Task[];
}

/** Every record this browser holds, keyed by entity/id. Deterministic, so it can be hashed and diffed. */
export function project(db: DB, o: ProjectOptions): Map<string, Rec> {
  const out = new Map<string, Rec>();
  const put = (entity: Entity, id: string, payload: Payload) => out.set(keyOf(entity, id), { entity, id, payload });

  const s: Payload = {};
  for (const k of SYNCED_SETTINGS) s[k] = db.settings[k];
  put('settings', 'main', s);

  for (const l of db.lists) {
    const p: Payload = { name: l.name, color: toHex(l.color), emoji: l.icon === '•' ? '' : l.icon };
    if (l.locked !== undefined) p.locked = !!l.locked;
    put('list', l.id, p);
  }

  const tagId = (name: string) => {
    const k = name.trim().toLowerCase();
    if (!o.tagIds[k]) { o.tagIds[k] = o.newId(); o.tagNames[o.tagIds[k]] = name.trim(); }
    return o.tagIds[k];
  };
  for (const t of o.storeTasks ? o.storeTasks(db.tasks) : db.tasks) {
    if (t.veiled && t.sealed && t.sealScope === 'list') {
      // Everything private is in the blob; replace whatever the server had (including fields
      // only other apps know), so nothing readable is left next to it.
      put('task', t.id, { _replace: true, listId: t.listId, locked: !!t.locked, sealed: t.sealed, sealScope: 'list', createdAt: t.createdAt, sort: t.order });
      continue;
    }
    const tagIds = [...new Set(t.tags.filter(x => x.trim()).map(tagId))].sort();
    const p: Payload = {
      title: t.title, notes: t.notes, priority: t.priority, bucket: t.when,
      dueDate: t.dueDate, dueTime: t.dueTime, listId: t.listId, tagIds,
      completed: !!t.completedAt, completedAt: t.completedAt, createdAt: t.createdAt, sort: t.order,
    };
    if (t.locked !== undefined) p.locked = !!t.locked;
    if (t.veiled && t.sealed) {
      // Locked task: title and dates stay readable; notes and checklist are only in the blob.
      p.notes = ''; p.sealed = t.sealed; p.sealScope = 'task';
      put('task', t.id, p);
      continue;
    }
    if (t.sealed === null) { p.sealed = null; p.sealScope = null; }   // lock removed: clear the blob
    put('task', t.id, p);
    t.checklist.forEach((c, i) => put('checklist_item', c.id, { taskId: t.id, title: c.title, done: c.done, sort: i }));
  }
  for (const [id, name] of Object.entries(o.tagNames)) put('tag', id, { name });

  for (const h of db.habits) {
    const p: Payload = {
      name: h.name, subtitle: h.description, emoji: h.icon, color: toHex(h.color), frequency: h.frequency,
      weekdays: [...h.weekdays].sort((a, b) => a - b), weeklyTarget: h.timesPerWeek,
      goalType: h.goalType === 'amount' ? 'amount' : 'all', target: h.target, unit: h.unit,
      startDate: h.startDate, endDate: h.endDate, goalDays: h.goalDays, archived: h.archived,
      createdAt: h.createdAt, achievedAt: h.achievedAt, sort: h.order,
    };
    if (EMOJI_ICON[h.icon]) p.icon = EMOJI_ICON[h.icon];
    put('habit', h.id, p);
    const days = new Set([...Object.keys(h.logs), ...Object.keys(h.notes).filter(d => h.notes[d]?.trim())]);
    for (const day of days) {
      put('habit_log', `${h.id}_${day}`, { habitId: h.id, day, count: h.logs[day] ?? 0, note: h.notes[day] ?? '' });
    }
  }

  for (const f of db.focus) {
    put('focus_session', f.id, {
      startedAt: f.startedAt, plannedSeconds: f.minutes * 60, actualSeconds: f.minutes * 60,
      kind: f.kind === 'focus' ? 'focus' : 'shortBreak', completed: f.completed, taskId: f.taskId,
    });
  }
  for (const c of db.countdowns) put('countdown', c.id, { title: c.title, date: c.date, color: toHex(c.color) });

  if (o.includeManifest) {
    for (const m of db.manifestations) {
      put('manifestation', m.id, {
        title: m.title, details: m.details, category: m.category, tracking: m.tracking, status: m.status,
        target: m.target, baseline: m.baseline, unit: m.unit, startDate: m.startDate, deadline: m.deadline,
        affirmation: m.affirmation, createdAt: m.createdAt, completedAt: m.completedAt,
        celebrated: m.celebrated, sort: m.order, pinned: !!m.pinned,
      });
      m.milestones.forEach((x, i) => put('manifest_milestone', x.id, { manifestationId: m.id, title: x.title, done: x.done, doneAt: x.doneAt, sort: i }));
      for (const x of m.logs) put('manifest_entry', x.id, { manifestationId: m.id, date: x.date, amount: x.amount, note: x.note });
      for (const x of m.notes) put('manifest_note', x.id, { manifestationId: m.id, text: x.text, kind: x.kind, createdAt: x.createdAt });
    }
    for (const i of db.images) {
      put('manifest_image', i.id, {
        manifestationId: i.manifestationId, caption: i.caption, width: i.width, height: i.height,
        path: i.path, createdAt: i.createdAt, sort: i.order,
      });
    }
  }
  for (const b of db.books) {
    put('book', b.id, {
      title: b.title, author: b.author, status: b.status, coverUrl: b.coverUrl, coverId: b.coverId, coverPath: b.coverPath,
      totalPages: b.totalPages, currentPage: b.currentPage, percent: b.percent, startedAt: b.startedAt, finishedAt: b.finishedAt,
      rating: b.rating, notes: b.notes, createdAt: b.createdAt, sort: b.order,
    });
  }
  return out;
}

/** The parent key of a record (itself for top-level records). */
export function topKey(r: Rec): string {
  const p = PARENT[r.entity];
  if (!p) return keyOf(r.entity, r.id);
  return keyOf(p.parent, str(r.payload[p.field]));
}

// ——— Records → web data ———

type Mirror = Map<string, Row>;

/** Children of each parent, sorted, from the server mirror. */
export function indexChildren(mirror: Mirror): Map<string, Row[]> {
  const idx = new Map<string, Row[]>();
  for (const r of mirror.values()) {
    if (r.deleted || !PARENT[r.entity]) continue;
    const k = topKey(r);
    const list = idx.get(k);
    if (list) list.push(r); else idx.set(k, [r]);
  }
  for (const list of idx.values()) list.sort((a, b) => num(a.payload.sort) - num(b.payload.sort) || a.id.localeCompare(b.id));
  return idx;
}

export function buildList(r: Row): TaskList {
  const p = r.payload;
  const l: TaskList = { id: r.id, name: str(p.name, 'List'), color: fromHex(p.color, '#4A6B12'), icon: str(p.emoji) || '•' };
  if (typeof p.locked === 'boolean') l.locked = p.locked;
  return l;
}

export function buildTask(r: Row, kids: Row[], tagNames: Record<string, string>): Task {
  const p = r.payload;
  const sealed = typeof p.sealed === 'string' && p.sealed ? p.sealed : null;
  if (sealed && str(p.sealScope) === 'list') {
    // Encrypted until unlocked (lockbox.ts opens it).
    return {
      id: r.id, title: '', notes: '', priority: 0, when: 'inbox', dueDate: null, dueTime: null, tags: [], checklist: [],
      listId: strOrNull(p.listId), completedAt: null, createdAt: str(p.createdAt, r.client_ts), order: num(p.sort, Date.now()),
      locked: bool(p.locked), sealed, sealScope: 'list', veiled: true,
    };
  }
  const checklist: ChecklistItem[] = kids
    .filter(k => k.entity === 'checklist_item')
    .map(k => ({ id: k.id, title: str(k.payload.title), done: bool(k.payload.done) }));
  const bucket = str(p.bucket, 'inbox');
  return {
    id: r.id, title: str(p.title), notes: str(p.notes),
    priority: (Math.max(0, Math.min(3, num(p.priority))) as Task['priority']),
    when: (bucket === 'anytime' || bucket === 'someday' ? bucket : 'inbox'),
    dueDate: strOrNull(p.dueDate)?.slice(0, 10) ?? null, dueTime: strOrNull(p.dueTime),
    tags: (Array.isArray(p.tagIds) ? p.tagIds : []).map(id => tagNames[String(id)]).filter((x): x is string => !!x),
    checklist, listId: strOrNull(p.listId),
    completedAt: bool(p.completed) ? (strOrNull(p.completedAt) ?? r.client_ts) : null,
    createdAt: str(p.createdAt, r.client_ts), order: num(p.sort, Date.now()),
    ...(typeof p.locked === 'boolean' ? { locked: p.locked } : {}),
    ...(sealed ? { notes: '', checklist: [], sealed, sealScope: 'task' as const, veiled: true } : p.sealed === null ? { sealed: null } : {}),
  };
}

export function buildImage(r: Row): VisionImage {
  const p = r.payload;
  return {
    id: r.id, manifestationId: strOrNull(p.manifestationId), caption: str(p.caption),
    width: Math.max(1, num(p.width, 1)), height: Math.max(1, num(p.height, 1)), path: strOrNull(p.path),
    createdAt: str(p.createdAt, r.client_ts), order: num(p.sort, Date.now()),
  };
}

export function buildBook(r: Row): Book {
  const p = r.payload;
  const status = str(p.status, 'want');
  const coverPath = strOrNull(p.coverPath);
  return {
    id: r.id, title: str(p.title), author: str(p.author),
    status: status === 'reading' || status === 'done' ? status : 'want',
    coverUrl: strOrNull(p.coverUrl),
    coverId: strOrNull(p.coverId) ?? (coverPath ? coverPath.split('/').pop()!.replace(/\.[a-z]+$/i, '') : null), coverPath,
    totalPages: Math.max(0, Math.round(num(p.totalPages))), currentPage: Math.max(0, Math.round(num(p.currentPage))),
    percent: Math.max(0, Math.min(100, num(p.percent))),
    startedAt: strOrNull(p.startedAt)?.slice(0, 10) ?? null, finishedAt: strOrNull(p.finishedAt)?.slice(0, 10) ?? null,
    rating: Math.max(0, Math.min(5, Math.round(num(p.rating)))), notes: str(p.notes),
    createdAt: str(p.createdAt, r.client_ts), order: num(p.sort, Date.now()),
  };
}

export function buildHabit(r: Row, kids: Row[]): Habit {
  const p = r.payload;
  const logs: Record<string, number> = {};
  const notes: Record<string, string> = {};
  for (const k of kids) {
    if (k.entity !== 'habit_log') continue;
    const day = str(k.payload.day);
    if (!day) continue;
    const c = num(k.payload.count);
    if (c > 0) logs[day] = c;
    const n = str(k.payload.note);
    if (n) notes[day] = n;
  }
  const freq = str(p.frequency, 'daily');
  const icon = str(p.emoji) || ICON_EMOJI[str(p.icon)] || '🌱';
  return {
    id: r.id, name: str(p.name), description: str(p.subtitle), icon, color: fromHex(p.color, '#4A6B12'),
    frequency: (freq === 'weekly' || freq === 'specificDays' ? freq : 'daily'),
    weekdays: Array.isArray(p.weekdays) ? p.weekdays.map(Number).filter(n => n >= 0 && n <= 6) : [1, 2, 3, 4, 5],
    timesPerWeek: num(p.weeklyTarget, 3), goalType: str(p.goalType) === 'amount' ? 'amount' : 'all',
    target: Math.max(1, num(p.target, 1)), unit: str(p.unit),
    startDate: str(p.startDate) || str(p.createdAt, r.client_ts).slice(0, 10), endDate: strOrNull(p.endDate),
    goalDays: num(p.goalDays), archived: bool(p.archived), createdAt: str(p.createdAt, r.client_ts),
    achievedAt: strOrNull(p.achievedAt), order: num(p.sort, Date.now()), logs, notes,
  };
}

export function buildFocus(r: Row): FocusSession {
  const p = r.payload;
  const secs = num(p.actualSeconds) || num(p.plannedSeconds);
  return {
    id: r.id, startedAt: str(p.startedAt, r.client_ts), minutes: Math.max(1, Math.round(secs / 60)),
    kind: str(p.kind, 'focus') === 'focus' ? 'focus' : 'break', completed: bool(p.completed), taskId: strOrNull(p.taskId),
  };
}

export function buildCountdown(r: Row): Countdown {
  const p = r.payload;
  return { id: r.id, title: str(p.title), date: str(p.date).slice(0, 10), color: fromHex(p.color, '#C9912A') };
}

export function buildManifestation(r: Row, kids: Row[]): Manifestation {
  const p = r.payload;
  const m: Manifestation = {
    id: r.id, title: str(p.title), details: str(p.details),
    category: str(p.category, 'growth') as Manifestation['category'],
    tracking: str(p.tracking, 'amount') as Manifestation['tracking'],
    status: str(p.status, 'inProgress') as Manifestation['status'],
    target: num(p.target, 1), baseline: num(p.baseline), unit: str(p.unit),
    startDate: str(p.startDate).slice(0, 10) || str(p.createdAt, r.client_ts).slice(0, 10),
    deadline: strOrNull(p.deadline)?.slice(0, 10) ?? null, affirmation: str(p.affirmation),
    milestones: [], logs: [], notes: [],
    createdAt: str(p.createdAt, r.client_ts), completedAt: strOrNull(p.completedAt),
    celebrated: num(p.celebrated), order: num(p.sort, Date.now()), pinned: bool(p.pinned),
  };
  for (const k of kids) {
    const q = k.payload;
    if (k.entity === 'manifest_milestone') m.milestones.push({ id: k.id, title: str(q.title), done: bool(q.done), doneAt: strOrNull(q.doneAt) });
    else if (k.entity === 'manifest_entry') m.logs.push({ id: k.id, date: str(q.date, k.client_ts), amount: num(q.amount), note: str(q.note) });
    else if (k.entity === 'manifest_note') m.notes.push({ id: k.id, text: str(q.text), kind: str(q.kind, 'reflection') as Manifestation['notes'][number]['kind'], createdAt: str(q.createdAt, k.client_ts) });
  }
  m.logs.sort((a, b) => a.date.localeCompare(b.date));
  m.notes.sort((a, b) => a.createdAt.localeCompare(b.createdAt));
  return m;
}

export function applySettings(s: Settings, p: Payload): Settings {
  const next = { ...s } as Record<string, unknown>;
  for (const k of SYNCED_SETTINGS) if (k in p && p[k] !== null && p[k] !== undefined && typeof p[k] === typeof s[k]) next[k] = p[k];
  // The lock password's check value is never replaced by an empty one (a device that hasn't set it yet).
  if (!p.lockCheck && s.lockCheck) { next.lockCheck = s.lockCheck; next.lockHint = s.lockHint; }
  return next as unknown as Settings;
}

// ——— Hashing ———

/** Stable JSON (sorted keys) so equal payloads always hash the same. */
export function stable(v: unknown): string {
  if (v === undefined) return 'null';
  if (v === null || typeof v !== 'object') return JSON.stringify(v);
  if (Array.isArray(v)) return `[${v.map(stable).join(',')}]`;
  const o = v as Record<string, unknown>;
  return `{${Object.keys(o).sort().map(k => `${JSON.stringify(k)}:${stable(o[k])}`).join(',')}}`;
}

/** cyrb53: fast, well-distributed 53-bit string hash. */
export function hash(s: string): string {
  let h1 = 0xdeadbeef, h2 = 0x41c6ce57;
  for (let i = 0; i < s.length; i++) {
    const ch = s.charCodeAt(i);
    h1 = Math.imul(h1 ^ ch, 2654435761);
    h2 = Math.imul(h2 ^ ch, 1597334677);
  }
  h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507) ^ Math.imul(h2 ^ (h2 >>> 13), 3266489909);
  h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507) ^ Math.imul(h1 ^ (h1 >>> 13), 3266489909);
  return (4294967296 * (2097151 & h2) + (h1 >>> 0)).toString(36);
}

export const recHash = (r: Rec) => hash(stable(r.payload));

/** Does this browser hold anything worth keeping (beyond untouched defaults)? */
export function hasUserData(db: DB): boolean {
  return db.tasks.length + db.habits.length + db.lists.length + db.countdowns.length + db.manifestations.length + db.focus.length
    + db.images.length + db.books.length > 0;
}

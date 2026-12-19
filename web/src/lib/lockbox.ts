import { useSyncExternalStore } from 'react';
import type { ChecklistItem, DB, Priority, Task, TaskList, When } from './types';
import { getDB, setTaskStoreTransform, subscribe, update } from './store';

/**
 * Locked lists and tasks — like locked notes in Apple Notes.
 *
 * One password per account protects everything. It never leaves the device: a key is derived
 * from it (PBKDF2-SHA256, 600,000 rounds, random salt) and locked content is encrypted with
 * AES-256-GCM before it is stored or synced. The server and other devices only ever see the
 * encrypted blob; the same password opens it in every Karma app.
 *
 *   • A locked task keeps its title visible; its notes and checklist are encrypted.
 *   • A locked list hides everything about its tasks (title, dates, notes, checklist, tags…).
 *
 * Blob format (shared with the iPhone/Mac apps): "k1.<salt>.<iv>.<ciphertext+tag>" (base64).
 * The plaintext is JSON using the sync field names (see docs/SYNC.md).
 *
 * In memory, unlocked tasks hold their plain content; whatever is written to localStorage or
 * sent to the server goes through storeForm() and is encrypted. Locking again wipes the plain
 * content from memory.
 */

export const ITERATIONS = 600_000;
const CHECK_PLAINTEXT = 'karma-lock-v1';

type Scope = 'task' | 'list';
interface State { unlocked: boolean; error: string | null; busy: boolean }

let state: State = { unlocked: false, error: null, busy: false };
const subs = new Set<() => void>();
const setState = (p: Partial<State>) => { state = { ...state, ...p }; subs.forEach(f => f()); };
export function useLockbox() { return useSyncExternalStore(cb => { subs.add(cb); return () => subs.delete(cb); }, () => state); }
export const isUnlocked = () => state.unlocked;
export const hasPassword = () => !!getDB().settings.lockCheck;

// ——— Crypto ———

const b64 = (b: Uint8Array) => { let s = ''; for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000)); return btoa(s); };
const unb64 = (s: string) => Uint8Array.from(atob(s), c => c.charCodeAt(0));

/** Keys by salt (base64), only while unlocked. Old passwords' keys join when used. */
const keys = new Map<string, CryptoKey>();
let currentSalt: string | null = null;

async function derive(password: string, salt: Uint8Array): Promise<CryptoKey> {
  const base = await crypto.subtle.importKey('raw', new TextEncoder().encode(password.normalize('NFC')), 'PBKDF2', false, ['deriveKey']);
  return crypto.subtle.deriveKey({ name: 'PBKDF2', salt: salt as BufferSource, iterations: ITERATIONS, hash: 'SHA-256' },
    base, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
}

async function sealWith(key: CryptoKey, salt: string, plain: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(plain)));
  return `k1.${salt}.${b64(iv)}.${b64(ct)}`;
}

function parse(blob: string): { salt: string; iv: Uint8Array; ct: Uint8Array } | null {
  const p = blob.split('.');
  if (p.length !== 4 || p[0] !== 'k1') return null;
  try { return { salt: p[1], iv: unb64(p[2]), ct: unb64(p[3]) }; } catch { return null; }
}

async function openWith(key: CryptoKey, blob: string): Promise<string | null> {
  const p = parse(blob);
  if (!p) return null;
  try {
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: p.iv as BufferSource }, key, p.ct as BufferSource);
    return new TextDecoder().decode(plain);
  } catch { return null; }
}

export const saltOf = (blob: string | null | undefined) => (blob ? parse(blob)?.salt ?? null : null);

// ——— Password ———

/** First time: choose the password that protects every locked list and task. */
export async function setPassword(password: string, hint: string) {
  setState({ busy: true, error: null });
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const key = await derive(password, salt);
  const s = b64(salt);
  const check = await sealWith(key, s, CHECK_PLAINTEXT);
  keys.set(s, key); currentSalt = s;
  failed.clear();
  update(d => ({ ...d, settings: { ...d.settings, lockCheck: check, lockHint: hint.trim().slice(0, 120) } }));
  setState({ unlocked: true, busy: false });
  touch();
  void revealAll();
}

/** Unlock with the account's password. Returns false (and sets an error) if it's wrong. */
export async function unlock(password: string): Promise<boolean> {
  const check = getDB().settings.lockCheck;
  const salt = saltOf(check);
  if (!check || !salt) return false;
  setState({ busy: true, error: null });
  const key = await derive(password, unb64(salt));
  if (await openWith(key, check) !== CHECK_PLAINTEXT) {
    setState({ busy: false, error: 'Wrong password. Try again.' });
    return false;
  }
  keys.set(salt, key); currentSalt = salt;
  failed.clear();
  setState({ unlocked: true, busy: false, error: null });
  touch();
  await revealAll();
  return true;
}

/** Open items that were locked with an earlier password (after a reset). */
export async function unlockOlder(password: string, blob: string): Promise<boolean> {
  const salt = saltOf(blob);
  if (!salt) return false;
  setState({ busy: true, error: null });
  const key = await derive(password, unb64(salt));
  if (await openWith(key, blob) === null) { setState({ busy: false, error: 'That password didn’t open it.' }); return false; }
  keys.set(salt, key);
  failed.clear();
  setState({ busy: false });
  await revealAll();
  return true;
}

/** Lock now: forget the keys and remove every locked task's plain content from memory. */
export async function lockNow() {
  if (!state.unlocked) return;
  await ensureSealed();
  const lists = listMap(getDB());
  update(d => ({ ...d, tasks: d.tasks.map(t => (scopeOf(t, lists) && !t.veiled ? storeFormOne(t, lists) : t)) }));
  keys.clear(); currentSalt = null;
  cache.clear();
  failed.clear();
  setState({ unlocked: false, error: null });
}

/** Change the password (while unlocked). Everything is re-encrypted with the new one. */
export async function changePassword(current: string, next: string, hint: string): Promise<boolean> {
  const check = getDB().settings.lockCheck;
  const salt = saltOf(check);
  if (!salt) return false;
  setState({ busy: true, error: null });
  const oldKey = await derive(current, unb64(salt));
  if (await openWith(oldKey, check) !== CHECK_PLAINTEXT) { setState({ busy: false, error: 'The current password is wrong.' }); return false; }
  keys.set(salt, oldKey);
  await revealAll();
  const s = crypto.getRandomValues(new Uint8Array(16));
  const key = await derive(next, s);
  const newSalt = b64(s);
  keys.set(newSalt, key); currentSalt = newSalt;
  const newCheck = await sealWith(key, newSalt, CHECK_PLAINTEXT);
  cache.clear();                         // every protected task is re-encrypted with the new key
  update(d => ({ ...d, settings: { ...d.settings, lockCheck: newCheck, lockHint: hint.trim().slice(0, 120) } }));
  setState({ busy: false, unlocked: true });
  await ensureSealed();
  touch();
  return true;
}

/**
 * Forgot the password: set a new one. Like Apple Notes, items locked with the old password
 * stay locked with it (they can still be opened with the old password); new locks use the new one.
 */
export async function resetPassword(next: string, hint: string) {
  keys.clear(); cache.clear(); failed.clear();
  await setPassword(next, hint);
}

// ——— What's protected, and its private fields ———

const listMap = (d: DB) => new Map(d.lists.map(l => [l.id, l]));

export function scopeOf(t: Task, lists: Map<string, TaskList>): Scope | null {
  if (t.listId && lists.get(t.listId)?.locked) return 'list';
  if (t.locked) return 'task';
  return null;
}

/** A task whose content is encrypted right now, and which belongs to a locked list. */
export const isHiddenTask = (t: Task) => !!t.veiled && t.sealScope === 'list';

const BLANK = { title: '', notes: '', checklist: [] as ChecklistItem[], priority: 0 as Priority, when: 'inbox' as When, dueDate: null, dueTime: null, tags: [] as string[], completedAt: null };

/**
 * Fields other Karma apps keep on a task that this one doesn't show (an iPhone reminder, say).
 * The sync engine supplies them so locking a whole list encrypts them too instead of dropping them.
 */
let extraFor: (id: string) => Record<string, unknown> = () => ({});
export function setSealExtraProvider(fn: (id: string) => Record<string, unknown>) { extraFor = fn; }

/** The private part of a task, in sync field names. */
function privateOf(t: Task, scope: Scope): Record<string, unknown> {
  const base: Record<string, unknown> = { ...(scope === 'list' ? extraFor(t.id) : {}), ...(t.sealedExtra ?? {}), notes: t.notes, checklist: t.checklist.map(c => ({ id: c.id, title: c.title, done: c.done })) };
  if (scope === 'list') {
    Object.assign(base, {
      title: t.title, priority: t.priority, bucket: t.when, dueDate: t.dueDate, dueTime: t.dueTime,
      tags: t.tags, completed: !!t.completedAt, completedAt: t.completedAt,
    });
  }
  return base;
}

const KNOWN = new Set(['notes', 'checklist', 'title', 'priority', 'bucket', 'dueDate', 'dueTime', 'tags', 'completed', 'completedAt']);

function applyPrivate(t: Task, obj: Record<string, unknown>, scope: Scope): Task {
  const str = (v: unknown, d = '') => (typeof v === 'string' ? v : d);
  const extra: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(obj)) if (!KNOWN.has(k)) extra[k] = v;
  const checklist = Array.isArray(obj.checklist)
    ? (obj.checklist as Record<string, unknown>[]).map(c => ({ id: str(c.id) || Math.random().toString(36).slice(2), title: str(c.title), done: c.done === true }))
    : [];
  const out: Task = { ...t, notes: str(obj.notes), checklist, veiled: false, sealedExtra: Object.keys(extra).length ? extra : undefined };
  if (scope === 'list') {
    const bucket = str(obj.bucket, 'inbox');
    Object.assign(out, {
      title: str(obj.title), priority: Math.max(0, Math.min(3, Number(obj.priority) || 0)) as Priority,
      when: (bucket === 'anytime' || bucket === 'someday' ? bucket : 'inbox') as When,
      dueDate: typeof obj.dueDate === 'string' && obj.dueDate ? obj.dueDate.slice(0, 10) : null,
      dueTime: typeof obj.dueTime === 'string' && obj.dueTime ? obj.dueTime : null,
      tags: Array.isArray(obj.tags) ? obj.tags.filter((x): x is string => typeof x === 'string') : [],
      completedAt: obj.completed === true ? (str(obj.completedAt) || t.createdAt) : null,
    });
  }
  return out;
}

// ——— Encrypted forms ———

/** Fresh blobs for the current plain content: task id → { content fingerprint, blob }. */
const cache = new Map<string, { fp: string; blob: string }>();
/** Blobs this session couldn't open (another password); not retried until a new key arrives. */
const failed = new Set<string>();

const fingerprint = (t: Task, scope: Scope) => `${scope}|${JSON.stringify(privateOf(t, scope))}`;

/** Protected tasks whose newest content isn't encrypted yet (for a few milliseconds after an edit). */
const pending = new Set<string>();
export const isSealPending = (id: string) => pending.has(id);

function storeFormOne(t: Task, lists: Map<string, TaskList>): Task {
  // Encrypted and not opened here: stored exactly as received, whatever its list says now.
  if (t.veiled) return t;
  const scope = scopeOf(t, lists);
  if (!scope) {
    pending.delete(t.id);
    // No longer protected: plain again.
    return t.sealed || t.veiled !== undefined || t.sealScope ? { ...t, sealed: null, sealScope: null, veiled: undefined, sealedExtra: undefined } : t;
  }
  const c = cache.get(t.id);
  if (!c || c.fp !== fingerprint(t, scope)) {
    // Not encrypted yet; ensureSealed() is already on it. Keep the last encrypted form if there
    // is one, otherwise keep the content as is for this moment rather than lose it.
    pending.add(t.id);
    return t.sealed && t.sealScope === scope ? { ...t, ...hiddenFields(scope), veiled: true, sealedExtra: undefined } : t;
  }
  pending.delete(t.id);
  return { ...t, ...hiddenFields(scope), sealed: c.blob, sealScope: scope, veiled: true, sealedExtra: undefined };
}

const hiddenFields = (scope: Scope) => (scope === 'list' ? BLANK : { notes: '', checklist: [] as ChecklistItem[] });

/** The form of these tasks that may be stored or synced. */
export function storeForm(tasks: Task[]): Task[] {
  const lists = listMap(getDB());
  return tasks.map(t => storeFormOne(t, lists));
}
setTaskStoreTransform(storeForm);

/** Encrypt anything whose plain content changed. */
let sealing: Promise<void> | null = null;
async function ensureSealed(): Promise<void> {
  if (sealing) { await sealing; }
  const key = currentSalt ? keys.get(currentSalt) : undefined;
  if (!key || !currentSalt) return;
  const d = getDB();
  const lists = listMap(d);
  const todo: { t: Task; scope: Scope; fp: string }[] = [];
  for (const t of d.tasks) {
    const scope = scopeOf(t, lists);
    if (!scope || t.veiled) continue;
    const fp = fingerprint(t, scope);
    const c = cache.get(t.id);
    // Also re-encrypt blobs made with an older password, so everything moves to the current one.
    if (c?.fp === fp && saltOf(c.blob) === currentSalt) continue;
    todo.push({ t, scope, fp });
  }
  if (!todo.length) return;
  const salt = currentSalt;
  sealing = (async () => {
    for (const { t, scope, fp } of todo) cache.set(t.id, { fp, blob: await sealWith(key, salt, JSON.stringify(privateOf(t, scope))) });
  })();
  await sealing;
  sealing = null;
  touch();
}

/** Decrypt every encrypted task we have a key for. */
let revealing = false;
async function revealAll() {
  if (!state.unlocked || revealing) return;
  const d = getDB();
  const lists = listMap(d);
  const targets = d.tasks.filter(t => t.veiled && t.sealed && !failed.has(t.sealed));
  if (!targets.length) return;
  revealing = true;
  const opened = new Map<string, Task>();
  try {
    for (const t of targets) {
      const salt = saltOf(t.sealed);
      const key = salt ? keys.get(salt) : undefined;
      const plain = key ? await openWith(key, t.sealed!) : null;
      if (plain === null) { failed.add(t.sealed!); continue; }
      let obj: Record<string, unknown> = {};
      try { obj = JSON.parse(plain) as Record<string, unknown>; } catch { failed.add(t.sealed!); continue; }
      const scope = (t.sealScope ?? 'task') as Scope;
      const open = applyPrivate(t, obj, scope);
      // Remember the blob for this exact content so nothing is re-encrypted or re-synced.
      const now = scopeOf(open, lists);
      if (now === scope && salt === currentSalt) cache.set(t.id, { fp: fingerprint(open, scope), blob: t.sealed! });
      opened.set(t.id, open);
    }
  } finally {
    revealing = false;
  }
  if (opened.size) {
    update(db => ({ ...db, tasks: db.tasks.map(t => {
      const o = opened.get(t.id);
      return o && t.veiled && t.sealed === o.sealed ? o : t;
    }) }));
  }
  void ensureSealed();
}

/** Re-save and notify listeners (so storage and sync pick up new blobs). */
function touch() { update(d => ({ ...d })); }

// Keep encrypted forms current, and open anything new that arrives while unlocked.
let scheduled = false;
subscribe(() => {
  // The password was changed on another device: lock, so the new one is needed.
  if (state.unlocked && currentSalt && saltOf(getDB().settings.lockCheck) !== currentSalt) { void lockNow(); return; }
  if (!state.unlocked || scheduled) return;
  scheduled = true;
  queueMicrotask(() => {
    scheduled = false;
    void ensureSealed();
    if (getDB().tasks.some(t => t.veiled && t.sealed && !failed.has(t.sealed))) void revealAll();
  });
});

/** Signing out: forget keys and open content without touching the store. */
export function forgetLockKeys() {
  keys.clear(); currentSalt = null; cache.clear(); failed.clear(); pending.clear();
  setState({ unlocked: false, error: null });
}

// ——— Changing what's locked (callers make sure we're unlocked first) ———

export function lockTask(id: string, on: boolean) {
  update(d => ({ ...d, tasks: d.tasks.map(t => t.id === id ? { ...t, locked: on } : t) }));
}

export function lockList(id: string, on: boolean) {
  update(d => ({ ...d, lists: d.lists.map(l => l.id === id ? { ...l, locked: on } : l) }));
}

/** Tasks that still need a password to read (with an older one after a reset). */
export function olderLocked(d: DB): Task[] {
  return d.tasks.filter(t => t.veiled && t.sealed && saltOf(t.sealed) !== saltOf(d.settings.lockCheck));
}

// ——— Auto-lock ———

let lastActivity = Date.now();
let hiddenAt = 0;
if (typeof window !== 'undefined') {
  for (const ev of ['pointerdown', 'keydown', 'wheel', 'touchstart']) addEventListener(ev, () => { lastActivity = Date.now(); }, { passive: true });
  setInterval(() => {
    const mins = getDB().settings.lockAfter;
    if (state.unlocked && mins > 0 && Date.now() - lastActivity > mins * 60_000) void lockNow();
  }, 10_000);
  document.addEventListener('visibilitychange', () => {
    const mins = getDB().settings.lockAfter;
    if (document.hidden) {
      hiddenAt = Date.now();
      if (mins === 0) void lockNow();
    } else if (state.unlocked && hiddenAt && mins > 0 && Date.now() - hiddenAt > mins * 60_000) {
      void lockNow();
    }
  });
}

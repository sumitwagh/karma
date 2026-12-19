import { useSyncExternalStore } from 'react';
import type { RealtimeChannel, SupabaseClient } from '@supabase/supabase-js';
import type { DB } from '../lib/types';
import { emptyDB, getDB, subscribe, update } from '../lib/store';
import { isVaultLocked } from '../lib/vault';
import { forgetLockKeys, isSealPending, setSealExtraProvider, storeForm } from '../lib/lockbox';
import { uploadPendingMedia } from '../lib/media';
import { getClient } from './client';
import { APP_VERSION } from './config';
import { idbDel, idbDelPrefix, idbGet, idbSet } from './idb';
import {
  ENTITY_ORDER, MANIFEST_ENTITIES, PARENT, applySettings, buildBook, buildCountdown, buildFocus, buildHabit, buildImage, buildList,
  buildManifestation, buildTask, hasUserData, indexChildren, keyOf, project, recHash, splitKey, topKey,
  type Entity, type Rec, type Row,
} from './canonical';

/**
 * Offline-first sync for the web.
 *
 * The app keeps working exactly as before against its local store. This engine watches the
 * store, turns it into shared records (canonical.ts) and compares them with a snapshot of
 * what was last in sync. Differences are pushed to the server, which resolves conflicts per
 * record (newest edit wins, measured by when the edit was made on the device). Changes from
 * other devices arrive over Realtime (or by polling as a safety net) and are folded back
 * into the store, except where this device has an unsent edit of its own, which then wins
 * or loses on the server like any other edit.
 *
 * Only one tab per browser syncs (Web Locks); other tabs see its changes through the
 * shared localStorage store.
 */

export type SyncStatus = 'local' | 'starting' | 'syncing' | 'synced' | 'offline' | 'error';

export interface SyncState {
  status: SyncStatus;
  pending: number;
  lastSynced: number | null;
  error: string | null;
  /** Set when this browser holds data that isn't in the account yet; the UI asks what to do. */
  merge: null | { tasks: number; habits: number; lists: number; goals: number };
}

interface Persisted {
  v: 1;
  uid: string;
  cursor: string | null;
  mirror: Record<string, Row>;
  snap: Record<string, string>;
  pendingTs: Record<string, string>;
  deferred: Record<string, 1>;
  tagIds: Record<string, string>;
  tagNames: Record<string, string>;
}

const OWNER_KEY = 'karma.owner';
const DEVICE_KEY = 'karma.device';
const BATCH = 400;
const POLL_MS = 5 * 60_000;

let ui: SyncState = { status: 'local', pending: 0, lastSynced: null, error: null, merge: null };
const subs = new Set<() => void>();
const setUI = (p: Partial<SyncState>) => { ui = { ...ui, ...p }; subs.forEach(f => f()); };
export const getSyncState = () => ui;
export function useSync(): SyncState {
  return useSyncExternalStore(cb => { subs.add(cb); return () => { subs.delete(cb); }; }, () => ui);
}

export function deviceId(): string {
  let id = localStorage.getItem(DEVICE_KEY);
  if (!id) { id = crypto.randomUUID(); localStorage.setItem(DEVICE_KEY, id); }
  return id;
}

export function deviceName(): string {
  const ua = navigator.userAgent;
  const browser = /Edg\//.test(ua) ? 'Edge' : /Firefox\//.test(ua) ? 'Firefox' : /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Browser';
  const os = /iPhone/.test(ua) ? 'iPhone' : /iPad/.test(ua) ? 'iPad' : /Android/.test(ua) ? 'Android' : /Mac OS X/.test(ua) ? 'Mac' : /Windows/.test(ua) ? 'Windows' : /Linux/.test(ua) ? 'Linux' : '';
  return os ? `${browser} on ${os}` : browser;
}

const newId = () => crypto.randomUUID();
const WEB_TASK_FIELDS = new Set(['title', 'notes', 'priority', 'bucket', 'dueDate', 'dueTime', 'listId', 'tagIds', 'completed',
  'completedAt', 'createdAt', 'sort', 'locked', 'sealed', 'sealScope']);
const isManifest = (e: Entity) => MANIFEST_ENTITIES.includes(e);

class Engine {
  private sb!: SupabaseClient;
  private st!: Persisted;
  private channel: RealtimeChannel | null = null;
  private unsub: (() => void) | null = null;
  private timer: number | undefined;
  private pollTimer: number | undefined;
  private saveTimer: number | undefined;
  private rtTimer: number | undefined;
  private rtBuffer: Row[] = [];
  private running = false;
  private queued: { pull: boolean } | null = null;
  private lastPull = 0;
  private wasLocked = isVaultLocked();
  private stopped = false;
  private lastErrorReport = 0;
  private decide: ((keep: boolean) => void) | null = null;

  readonly uid: string;
  constructor(uid: string) {
    this.uid = uid;
    // Task fields only other apps know, so locking a list on the web encrypts them too.
    setSealExtraProvider(id => {
      const r = this.st?.mirror[keyOf('task', id)];
      if (!r || r.deleted || typeof r.payload.sealed === 'string') return {};
      const out: Record<string, unknown> = {};
      for (const [k, v] of Object.entries(r.payload)) if (!WEB_TASK_FIELDS.has(k)) out[k] = v;
      return out;
    });
  }

  async start() {
    this.sb = await getClient();
    const saved = await idbGet<Persisted>(`sync:${this.uid}`).catch(() => undefined);
    const fresh = !saved || saved.uid !== this.uid;
    this.st = fresh ? this.blank() : saved;
    if (this.stopped) return;

    void this.sb.rpc('register_device', { p_device: deviceId(), p_name: deviceName(), p_platform: 'web', p_version: APP_VERSION })
      .then(({ error }) => { if (error) this.report('auth', `register_device: ${error.message}`); });

    if (fresh) await this.firstSync();
    if (this.stopped) return;

    this.unsub = subscribe(() => this.onLocalChange());
    addEventListener('online', this.onOnline);
    addEventListener('offline', this.onOffline);
    document.addEventListener('visibilitychange', this.onVisible);
    this.pollTimer = window.setInterval(() => { if (!document.hidden) this.sync(true); }, POLL_MS);
    this.subscribeRealtime();
    this.sync(true);
  }

  stop() {
    this.stopped = true;
    this.unsub?.();
    removeEventListener('online', this.onOnline);
    removeEventListener('offline', this.onOffline);
    document.removeEventListener('visibilitychange', this.onVisible);
    clearTimeout(this.timer); clearInterval(this.pollTimer); clearTimeout(this.rtTimer);
    if (this.channel) void this.sb.removeChannel(this.channel);
    this.channel = null;
    this.flushSave();
    this.decide?.(false);
  }

  /** The user's answer to "this browser has data that isn't in your account". */
  resolveMerge(keep: boolean) { this.decide?.(keep); }

  private blank(): Persisted {
    return { v: 1, uid: this.uid, cursor: null, mirror: {}, snap: {}, pendingTs: {}, deferred: {}, tagIds: {}, tagNames: {} };
  }

  // ——— First sync on this browser for this account ———

  private async firstSync() {
    setUI({ status: 'starting', error: null });
    const db = getDB();
    const owner = localStorage.getItem(OWNER_KEY);
    if (hasUserData(db) && owner !== this.uid) {
      const keep = await new Promise<boolean>(resolve => {
        this.decide = resolve;
        setUI({ merge: { tasks: db.tasks.length, habits: db.habits.length, lists: db.lists.length, goals: db.manifestations.length } });
      });
      this.decide = null;
      setUI({ merge: null });
      if (this.stopped) return;
      if (!keep) update(d => emptyDB(d.settings));
    }
    try {
      const rows = await this.fetchRows(null);
      // Server copies win over this browser's (they came from the account); anything only
      // here stays dirty and is uploaded by the first push.
      this.applyRows(rows, 'all');
      this.st.cursor = maxTs(rows, null);
      localStorage.setItem(OWNER_KEY, this.uid);
      this.save();
    } catch (e) {
      this.fail(e);
    }
  }

  // ——— Triggers ———

  private onLocalChange() {
    const locked = isVaultLocked();
    if (this.wasLocked && !locked) {
      // Goals were just decrypted: fold in anything that changed elsewhere while locked.
      const rows = Object.keys(this.st.deferred).map(k => this.st.mirror[k]).filter(Boolean);
      this.st.deferred = {};
      this.wasLocked = locked;
      if (rows.length) this.applyRows(rows, new Set());
    }
    this.wasLocked = locked;
    clearTimeout(this.timer);
    this.timer = window.setTimeout(() => this.sync(false), 900);
    setUI({ pending: this.countPending() });
  }

  private onOnline = () => this.sync(true);
  private onOffline = () => setUI({ status: 'offline' });
  private onVisible = () => { if (!document.hidden && Date.now() - this.lastPull > 30_000) this.sync(true); };

  /** Push local edits, then (optionally) fetch what changed elsewhere. Never runs twice at once. */
  sync(pull: boolean) {
    if (this.stopped) return;
    if (this.running) { this.queued = { pull: pull || !!this.queued?.pull }; return; }
    if (!navigator.onLine) { setUI({ status: 'offline', pending: this.countPending() }); return; }
    this.running = true;
    setUI({ status: 'syncing' });
    void (async () => {
      try {
        // Pictures first, so the records that point at them are complete when they arrive elsewhere.
        await uploadPendingMedia(this.sb, this.uid).catch(e => this.report('sync', `media upload: ${e instanceof Error ? e.message : String(e)}`));
        await this.push();
        if (pull) await this.pull();
        setUI({ status: 'synced', lastSynced: Date.now(), error: null, pending: this.countPending() });
      } catch (e) {
        this.fail(e);
      } finally {
        this.running = false;
        this.save();
        const q = this.queued;
        this.queued = null;
        if (q && !this.stopped) this.sync(q.pull);
      }
    })();
  }

  private fail(e: unknown) {
    const msg = e instanceof Error ? e.message : typeof e === 'object' && e && 'message' in e ? String((e as { message: unknown }).message) : String(e);
    const offline = !navigator.onLine || /fetch|network|Failed to|Load failed/i.test(msg);
    setUI({ status: offline ? 'offline' : 'error', error: offline ? null : msg, pending: this.countPending() });
    if (!offline) this.report('sync', msg);
    // Back off and try again.
    clearTimeout(this.timer);
    this.timer = window.setTimeout(() => this.sync(true), offline ? 15_000 : 60_000);
  }

  private report(kind: 'sync' | 'auth' | 'error', message: string) {
    if (Date.now() - this.lastErrorReport < 60_000) return;
    this.lastErrorReport = Date.now();
    void this.sb.from('client_errors').insert({ platform: 'web', app_version: APP_VERSION, kind, message: message.slice(0, 2000), context: { ua: navigator.userAgent.slice(0, 200) } });
  }

  // ——— Local projection & diff ———

  private project(): Map<string, Rec> {
    return project(getDB(), { tagIds: this.st.tagIds, tagNames: this.st.tagNames, includeManifest: !isVaultLocked(), newId, storeTasks: storeForm });
  }

  private diff(): { changes: (Rec & { deleted: boolean; client_ts: string; h: string })[] } {
    const P = this.project();
    const locked = isVaultLocked();
    const now = new Date().toISOString();
    const changes: (Rec & { deleted: boolean; client_ts: string; h: string })[] = [];
    // A locked task whose newest edit is still being encrypted waits for the next round.
    const waiting = (k: string) => {
      const [entity, id] = splitKey(k);
      if (entity === 'task') return isSealPending(id);
      if (entity === 'checklist_item') { const m = this.st.mirror[k]; const tid = m?.payload.taskId; return typeof tid === 'string' && isSealPending(tid); }
      return false;
    };
    for (const [k, rec] of P) {
      if (waiting(k)) continue;
      const h = recHash(rec);
      if (this.st.snap[k] !== h) {
        this.st.pendingTs[k] ??= now;
        changes.push({ ...rec, deleted: false, client_ts: this.st.pendingTs[k], h });
      }
    }
    for (const k of Object.keys(this.st.snap)) {
      if (P.has(k)) continue;
      const [entity, id] = splitKey(k);
      if (entity === 'section' || (locked && isManifest(entity)) || waiting(k)) continue;
      this.st.pendingTs[k] ??= now;
      changes.push({ entity, id, payload: {}, deleted: true, client_ts: this.st.pendingTs[k], h: '' });
    }
    return { changes };
  }

  private countPending(): number {
    if (!this.st) return 0;
    try { return this.diff().changes.length; } catch { return 0; }
  }

  private async push() {
    const { changes } = this.diff();
    if (!changes.length) return;

    // Safety net: if most of what was synced suddenly vanished locally (cleared storage,
    // a bug), don't delete it from the account. Rebuild this browser from the server.
    const deletes = changes.filter(c => c.deleted).length;
    const synced = Object.keys(this.st.snap).length;
    const intended = bulkAllowedUntil > Date.now();
    if (!intended && deletes > 20 && deletes > synced * 0.6) {
      this.report('sync', `Refused to delete ${deletes} of ${synced} records; restoring from the account`);
      this.st.snap = {}; this.st.pendingTs = {};
      const rows = await this.fetchRows(null);
      this.applyRows(rows, 'all');
      this.st.cursor = maxTs(rows, this.st.cursor);
      return;
    }

    const sent = new Map(changes.map(c => [keyOf(c.entity, c.id), c]));
    const rejected: Row[] = [];
    for (let i = 0; i < changes.length; i += BATCH) {
      const batch = changes.slice(i, i + BATCH).map(({ entity, id, payload, deleted, client_ts }) => ({ entity, id, payload, deleted, client_ts }));
      const { data, error } = await this.sb.rpc('push_records', { p_changes: batch, p_device: deviceId(), p_platform: 'web' });
      if (error) throw error;
      for (const row of (data ?? []) as (Row & { accepted: boolean })[]) {
        const k = keyOf(row.entity, row.id);
        const { accepted, ...r } = row;
        this.st.mirror[k] = r;
        if (accepted) {
          const c = sent.get(k);
          if (r.deleted) delete this.st.snap[k];
          else if (c) this.st.snap[k] = c.h;
          delete this.st.pendingTs[k];
        } else {
          delete this.st.pendingTs[k];
          rejected.push(r);
        }
      }
    }
    // A newer edit from another device beat ours: adopt it.
    if (rejected.length) this.applyRows(rejected, new Set(rejected.map(topKey)));
  }

  private async fetchRows(since: string | null): Promise<Row[]> {
    const out: Row[] = [];
    const page = 1000;
    for (let from = 0; ; from += page) {
      let q = this.sb.from('records')
        .select('entity,id,payload,deleted,client_ts,updated_at,device_id')
        .eq('user_id', this.uid)
        .order('updated_at').order('entity').order('id')
        .range(from, from + page - 1);
      if (since) q = q.gt('updated_at', since);
      const { data, error } = await q;
      if (error) throw error;
      out.push(...(data as Row[]));
      if (!data || data.length < page) break;
    }
    return out;
  }

  private async pull() {
    // Overlap the window a little: transactions can commit slightly out of order.
    const stale = !this.st.cursor || Date.now() - Date.parse(this.st.cursor) > 80 * 86_400_000;
    const since = stale ? null : new Date(Date.parse(this.st.cursor!) - 30_000).toISOString();
    const rows = await this.fetchRows(since);
    if (stale) {
      // Tombstones are purged after 90 days: anything synced here that the server no longer
      // has was deleted elsewhere long ago.
      const present = new Set(rows.map(r => keyOf(r.entity, r.id)));
      for (const k of Object.keys(this.st.snap)) {
        if (present.has(k) || !this.st.mirror[k]) continue;
        rows.push({ ...this.st.mirror[k], deleted: true, updated_at: new Date().toISOString() });
      }
    }
    this.applyRows(rows, new Set());
    this.st.cursor = maxTs(rows, this.st.cursor);
    this.lastPull = Date.now();
  }

  // ——— Realtime ———

  private subscribeRealtime() {
    this.channel = this.sb.channel(`records:${this.uid}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'records', filter: `user_id=eq.${this.uid}` }, msg => {
        const r = msg.new as Row | undefined;
        if (!r || !r.entity) return;
        this.rtBuffer.push({ entity: r.entity, id: r.id, payload: r.payload ?? {}, deleted: r.deleted, client_ts: r.client_ts, updated_at: r.updated_at, device_id: r.device_id });
        clearTimeout(this.rtTimer);
        this.rtTimer = window.setTimeout(() => this.flushRealtime(), 250);
      })
      .subscribe(status => {
        if (status === 'SUBSCRIBED') this.sync(true);           // catch up on anything missed while disconnected
      });
  }

  private flushRealtime() {
    const rows = this.rtBuffer;
    this.rtBuffer = [];
    if (!rows.length || this.stopped) return;
    if (this.running) { this.rtBuffer = rows.concat(this.rtBuffer); this.rtTimer = window.setTimeout(() => this.flushRealtime(), 300); return; }
    this.applyRows(rows, new Set());
    this.st.cursor = maxTs(rows, this.st.cursor);
    setUI({ status: 'synced', lastSynced: Date.now(), pending: this.countPending() });
    this.save();
  }

  // ——— Applying server records to the local store ———

  private applyRows(rows: Row[], force: Set<string> | 'all') {
    if (!rows.length) return;
    rows = [...rows].sort((a, b) => ENTITY_ORDER.indexOf(a.entity) - ENTITY_ORDER.indexOf(b.entity));
    const locked = isVaultLocked();
    const mirror = this.st.mirror;
    const changedTop = new Set<string>();
    const changedTags = new Set<string>();

    for (const r of rows) {
      const k = keyOf(r.entity, r.id);
      const old = mirror[k];
      // An older copy (e.g. a late realtime event) never overwrites a newer one.
      if (old && force !== 'all' && !force.has(topKey(r)) && Date.parse(old.updated_at) > Date.parse(r.updated_at)) continue;
      mirror[k] = r.deleted && old ? { ...r, payload: old.payload } : r;
      if (locked && isManifest(r.entity)) { this.st.deferred[k] = 1; continue; }
      if (r.entity === 'section') continue;
      if (r.entity === 'tag') { changedTags.add(r.id); continue; }
      changedTop.add(topKey(mirror[k]));
      if (old && PARENT[r.entity] && topKey(old) !== topKey(r)) changedTop.add(topKey(old));
    }

    if (changedTags.size) {
      for (const id of changedTags) {
        const r = mirror[keyOf('tag', id)];
        for (const [name, tid] of Object.entries(this.st.tagIds)) if (tid === id) delete this.st.tagIds[name];
        if (r && !r.deleted && typeof r.payload.name === 'string' && r.payload.name.trim()) {
          this.st.tagNames[id] = r.payload.name.trim();
          this.st.tagIds[r.payload.name.trim().toLowerCase()] = id;
        } else {
          delete this.st.tagNames[id];
        }
      }
      for (const r of Object.values(mirror)) {
        if (r.entity === 'task' && !r.deleted && Array.isArray(r.payload.tagIds) && r.payload.tagIds.some(t => changedTags.has(String(t)))) {
          changedTop.add(keyOf('task', r.id));
        }
      }
    }
    if (!changedTop.size) return;

    // Objects with an unsent local edit are left alone (unless forced): the next push
    // settles them on the server.
    const before = this.project();
    const dirtyTop = new Set<string>();
    for (const [k, rec] of before) if (this.st.snap[k] !== recHash(rec)) dirtyTop.add(topKey(rec));
    for (const k of Object.keys(this.st.snap)) {
      if (before.has(k)) continue;
      const m = mirror[k];
      dirtyTop.add(m ? topKey(m) : k);
    }

    const rebuild = [...changedTop].filter(t => force === 'all' || force.has(t) || !dirtyTop.has(t));
    if (!rebuild.length) return;
    const kids = indexChildren(new Map(Object.entries(mirror)));

    update(db => {
      const next: DB = { ...db };
      for (const t of rebuild) {
        const [entity, id] = splitKey(t);
        const r = mirror[t];
        const alive = !!r && !r.deleted;
        const children = kids.get(t) ?? [];
        switch (entity) {
          case 'settings': if (alive) next.settings = applySettings(next.settings, r.payload); break;
          case 'list': next.lists = upsert(next.lists, id, alive ? buildList(r) : null); break;
          case 'task': {
            const built = alive ? buildTask(r, children, this.st.tagNames) : null;
            // Our own encrypted copy coming back: keep the open version on screen.
            const mine = built?.veiled ? db.tasks.find(x => x.id === id && !x.veiled && storeForm([x])[0].sealed === built.sealed) : undefined;
            next.tasks = upsert(next.tasks, id, mine ?? built);
            break;
          }
          case 'manifest_image': next.images = upsert(next.images, id, alive ? buildImage(r) : null); break;
          case 'book': next.books = upsert(next.books, id, alive ? buildBook(r) : null); break;
          case 'habit': next.habits = upsert(next.habits, id, alive ? buildHabit(r, children) : null); break;
          case 'focus_session': next.focus = upsert(next.focus, id, alive ? buildFocus(r) : null); break;
          case 'countdown': next.countdowns = upsert(next.countdowns, id, alive ? buildCountdown(r) : null); break;
          case 'manifestation': next.manifestations = upsert(next.manifestations, id, alive ? buildManifestation(r, children) : null); break;
          default: break;
        }
      }
      return next;
    });

    // What's now on screen for those objects is, by definition, in sync.
    const after = this.project();
    const rebuilt = new Set(rebuild);
    for (const [k, rec] of after) {
      if (rebuilt.has(topKey(rec))) { this.st.snap[k] = recHash(rec); delete this.st.pendingTs[k]; }
    }
    for (const k of Object.keys(this.st.snap)) {
      if (after.has(k)) continue;
      const m = mirror[k];
      if (rebuilt.has(m ? topKey(m) : k)) { delete this.st.snap[k]; delete this.st.pendingTs[k]; }
    }
    this.save();
  }

  // ——— Persistence of the sync state ———

  private save() {
    clearTimeout(this.saveTimer);
    this.saveTimer = window.setTimeout(() => this.flushSave(), 400);
  }

  private flushSave() {
    clearTimeout(this.saveTimer);
    if (this.st) void idbSet(`sync:${this.uid}`, this.st).catch(() => undefined);
  }
}

function upsert<T extends { id: string }>(list: T[], id: string, item: T | null): T[] {
  const i = list.findIndex(x => x.id === id);
  if (!item) return i < 0 ? list : list.filter(x => x.id !== id);
  if (i < 0) return [...list, item];
  const copy = list.slice();
  copy[i] = item;
  return copy;
}

function maxTs(rows: Row[], cur: string | null): string | null {
  let m = cur ? Date.parse(cur) : 0;
  for (const r of rows) { const t = Date.parse(r.updated_at); if (t > m) m = t; }
  return m ? new Date(m).toISOString() : null;
}

// ——— Public API ———

let engine: Engine | null = null;
let bulkAllowedUntil = 0;
/** The next push may delete most records on purpose (Delete all data, Import, Load sample). */
export function allowBulkChange() { bulkAllowedUntil = Date.now() + 30_000; }
let releaseLock: (() => void) | null = null;
let wanted: string | null = null;

/** Start syncing for a signed-in user. Only the tab holding the lock runs the engine. */
export function startSync(uid: string) {
  if (engine?.uid === uid) return;
  stopSync();
  wanted = uid;
  setUI({ status: 'starting', error: null });
  const run = () => {
    engine = new Engine(uid);
    void engine.start().catch(e => setUI({ status: 'error', error: e instanceof Error ? e.message : String(e) }));
  };
  if ('locks' in navigator) {
    void navigator.locks.request('karma-sync', () => new Promise<void>(resolve => {
      if (wanted !== uid) { resolve(); return; }     // signed out while waiting for the lock
      releaseLock = resolve;
      if (!engine || engine.uid !== uid) run();
    }));
    // Another tab is syncing; this one shows its results through the shared store.
    setTimeout(() => { if (!engine) setUI({ status: 'synced' }); }, 1500);
  } else {
    run();
  }
}

export function stopSync() {
  wanted = null;
  engine?.stop();
  engine = null;
  releaseLock?.();
  releaseLock = null;
  setUI({ status: 'local', pending: 0, error: null, merge: null });
}

export function syncNow() { engine?.sync(true); }
export function resolveMerge(keep: boolean) { engine?.resolveMerge(keep); }

/** Signing out (or deleting the account): forget the sync state and clear this browser. */
export async function wipeLocal(uid: string | null) {
  stopSync();
  if (uid) await idbDel(`sync:${uid}`).catch(() => undefined);
  localStorage.removeItem(OWNER_KEY);
  localStorage.removeItem('karma.manifest.vault');
  localStorage.removeItem('karma.media.trash');
  forgetLockKeys();
  await idbDelPrefix('media:').catch(() => undefined);
  // The lock password belongs to the account: this browser forgets it too.
  update(d => emptyDB({ ...d.settings, manifestLock: false, name: '', lockCheck: '', lockHint: '' }));
}

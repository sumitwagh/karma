import { useEffect, useState } from 'react';
import type { SupabaseClient } from '@supabase/supabase-js';
import { idbDel, idbGet, idbSet } from '../cloud/idb';
import { getDB, update } from './store';
import { vaultKeyReady, vaultOpenBytes, vaultSealBytes } from './vault';

/**
 * Pictures: vision-board images and uploaded book covers.
 *
 * Each picture has an id. Its bytes live in this browser's IndexedDB under "media:<id>" and,
 * once signed in, in the private Supabase Storage bucket "media" at "<user id>/<id>.jpg"
 * (only that user can read it). Records point at the cloud path; other devices download the
 * picture the first time they show it.
 *
 * With the Manifest privacy lock on, vision-board pictures are stored encrypted in IndexedDB
 * with the Manifest key (AES-GCM), just like the goals themselves.
 */

const BUCKET = 'media';
const MAX_EDGE = 1600;
const QUALITY = 0.84;
const TRASH_KEY = 'karma.media.trash';

type Stored = { kind: 'plain'; blob: Blob } | { kind: 'enc'; iv: Uint8Array; ct: ArrayBuffer; type: string };

// ——— Preparing an upload ———

/** Downscale and re-encode a picture the user picked (also strips its location metadata). */
export async function prepareImage(file: File | Blob, maxEdge = MAX_EDGE): Promise<{ blob: Blob; width: number; height: number }> {
  if (file.size > 40 * 1024 * 1024) throw new Error('That picture is too large (over 40 MB).');
  let bmp: ImageBitmap;
  try {
    bmp = await createImageBitmap(file, { imageOrientation: 'from-image' });
  } catch {
    throw new Error('This picture format isn’t supported here. Try a JPEG, PNG or WebP.');
  }
  const scale = Math.min(1, maxEdge / Math.max(bmp.width, bmp.height));
  const w = Math.max(1, Math.round(bmp.width * scale));
  const h = Math.max(1, Math.round(bmp.height * scale));
  const canvas = document.createElement('canvas');
  canvas.width = w; canvas.height = h;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Couldn’t process the picture.');
  ctx.fillStyle = '#ffffff';
  ctx.fillRect(0, 0, w, h);                       // transparent PNGs get a white background in JPEG
  ctx.drawImage(bmp, 0, 0, w, h);
  bmp.close();
  const blob = await new Promise<Blob | null>(r => canvas.toBlob(r, 'image/jpeg', QUALITY));
  if (!blob) throw new Error('Couldn’t process the picture.');
  return { blob, width: w, height: h };
}

// ——— Local storage ———

const urls = new Map<string, string>();
const listeners = new Set<() => void>();
const bump = () => listeners.forEach(f => f());

/** Vision-board pictures follow the Manifest lock; book covers don't. */
const secretNow = (secret: boolean) => secret && getDB().settings.manifestLock;

export async function putLocal(id: string, blob: Blob, secret: boolean) {
  if (secretNow(secret)) {
    if (!vaultKeyReady()) throw new Error('Unlock Manifest to add pictures.');
    const { iv, ct } = await vaultSealBytes(await blob.arrayBuffer());
    await idbSet(`media:${id}`, { kind: 'enc', iv, ct, type: blob.type } satisfies Stored);
  } else {
    await idbSet(`media:${id}`, { kind: 'plain', blob } satisfies Stored);
  }
  forgetURL(id);
  bump();
}

async function getLocal(id: string): Promise<Blob | null> {
  const s = await idbGet<Stored>(`media:${id}`).catch(() => undefined);
  if (!s) return null;
  if (s.kind === 'plain') return s.blob;
  if (!vaultKeyReady()) return null;
  const bytes = await vaultOpenBytes(s.iv, s.ct).catch(() => null);
  return bytes ? new Blob([bytes], { type: s.type || 'image/jpeg' }) : null;
}

export async function removeLocal(id: string) {
  await idbDel(`media:${id}`).catch(() => undefined);
  forgetURL(id);
  bump();
}

function forgetURL(id: string) {
  const u = urls.get(id);
  if (u) { URL.revokeObjectURL(u); urls.delete(id); }
}

/** After the Manifest lock is turned on or off: re-store vision-board pictures to match. */
export async function restoreVisionPictures(encrypt: boolean) {
  for (const img of getDB().images) {
    const s = await idbGet<Stored>(`media:${img.id}`).catch(() => undefined);
    if (!s || (encrypt && s.kind === 'enc') || (!encrypt && s.kind === 'plain')) continue;
    if (encrypt && s.kind === 'plain') {
      const { iv, ct } = await vaultSealBytes(await s.blob.arrayBuffer());
      await idbSet(`media:${img.id}`, { kind: 'enc', iv, ct, type: s.blob.type } satisfies Stored);
    } else if (!encrypt && s.kind === 'enc') {
      const bytes = await vaultOpenBytes(s.iv, s.ct).catch(() => null);
      if (bytes) await idbSet(`media:${img.id}`, { kind: 'plain', blob: new Blob([bytes], { type: s.type || 'image/jpeg' }) } satisfies Stored);
    }
  }
}

/** When Manifest locks, drop decoded vision pictures from memory. */
export function forgetVisionURLs() {
  for (const img of getDB().images) forgetURL(img.id);
  bump();
}

// ——— Cloud ———

/** Remember a cloud file to delete (done on the next sync, so it also works offline). */
export function trashCloud(path: string | null) {
  if (!path) return;
  try {
    const list = JSON.parse(localStorage.getItem(TRASH_KEY) ?? '[]') as string[];
    if (!list.includes(path)) localStorage.setItem(TRASH_KEY, JSON.stringify([...list, path].slice(-500)));
  } catch { /* storage blocked */ }
}

/** Upload pictures that are only on this device, and delete trashed ones. Called before each sync push. */
export async function uploadPendingMedia(sb: SupabaseClient, uid: string) {
  const db = getDB();
  const jobs: { id: string; set: (path: string) => void }[] = [];
  for (const img of db.images) if (!img.path) jobs.push({ id: img.id, set: path => update(d => ({ ...d, images: d.images.map(i => i.id === img.id ? { ...i, path } : i) })) });
  for (const b of db.books) if (b.coverId && !b.coverPath) {
    const coverId = b.coverId;
    jobs.push({ id: coverId, set: path => update(d => ({ ...d, books: d.books.map(x => x.id === b.id && x.coverId === coverId ? { ...x, coverPath: path } : x) })) });
  }
  for (const job of jobs) {
    const blob = await getLocal(job.id);
    if (!blob) continue;                                       // not here (or Manifest locked): another time
    const path = `${uid}/${job.id}.jpg`;
    const { error } = await sb.storage.from(BUCKET).upload(path, blob, { contentType: 'image/jpeg', upsert: true, cacheControl: '31536000' });
    if (error) throw error;
    job.set(path);
  }

  let trash: string[] = [];
  try { trash = JSON.parse(localStorage.getItem(TRASH_KEY) ?? '[]') as string[]; } catch { /* ignore */ }
  const mine = trash.filter(p => p.startsWith(`${uid}/`));
  if (mine.length) {
    const { error } = await sb.storage.from(BUCKET).remove(mine);
    if (!error) localStorage.setItem(TRASH_KEY, JSON.stringify(trash.filter(p => !mine.includes(p))));
  }
}

const downloads = new Map<string, Promise<void>>();

async function download(id: string, path: string, secret: boolean) {
  const { getClient } = await import('../cloud/client');   // (same chunk; kept lazy-looking for clarity)
  const sb = await getClient();
  const { data, error } = await sb.storage.from(BUCKET).download(path);
  if (error || !data) throw error ?? new Error('Download failed');
  await putLocal(id, data, secret);
}

// ——— Showing a picture ———

export type MediaState = { url: string | null; status: 'loading' | 'ready' | 'missing' | 'locked' };

/** An object URL for a picture: from this device, or downloaded from the account. */
export function useMedia(id: string | null, path: string | null, secret = false): MediaState {
  const [, force] = useState(0);
  const [status, setStatus] = useState<MediaState['status']>('loading');
  useEffect(() => {
    const f = () => force(n => n + 1);
    listeners.add(f);
    return () => { listeners.delete(f); };
  }, []);

  const cached = id ? urls.get(id) ?? null : null;
  useEffect(() => {
    if (!id || cached) return;
    let live = true;
    void (async () => {
      const local = await getLocal(id);
      if (!live) return;
      if (local) {
        if (!urls.has(id)) urls.set(id, URL.createObjectURL(local));
        setStatus('ready'); force(n => n + 1);
        return;
      }
      if (secretNow(secret) && !vaultKeyReady()) { setStatus('locked'); return; }
      if (!path) { setStatus('missing'); return; }
      let p = downloads.get(id);
      if (!p) { p = download(id, path, secret); downloads.set(id, p); }
      try { await p; } catch { if (live) setStatus('missing'); downloads.delete(id); return; }
      downloads.delete(id);
      const got = await getLocal(id);
      if (!live) return;
      if (got) { if (!urls.has(id)) urls.set(id, URL.createObjectURL(got)); setStatus('ready'); force(n => n + 1); }
      else setStatus('missing');
    })();
    return () => { live = false; };
  }, [id, path, cached, secret]);

  if (!id) return { url: null, status: 'missing' };
  return cached ? { url: cached, status: 'ready' } : { url: null, status: status === 'ready' ? 'loading' : status };
}

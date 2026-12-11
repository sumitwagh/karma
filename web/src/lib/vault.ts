import { useSyncExternalStore } from 'react';
import type { Manifestation } from './types';
import { getDB, setPersistHook, update } from './store';

/**
 * Manifest privacy lock for the web.
 *
 * With the lock on, manifestations are never written to localStorage in plain text:
 * they're encrypted with AES-GCM using a key derived from your PIN (PBKDF2, 250k rounds).
 * While locked, they don't exist in memory either, so the screen has nothing to show.
 */
const VAULT_KEY = 'karma.manifest.vault';
const ITER = 250_000;

interface Blob { v: 1; salt: string; iv: string; ct: string }
interface State { locked: boolean; error: string | null }

let state: State = { locked: getDB().settings.manifestLock, error: null };
let key: CryptoKey | null = null;
let salt: Uint8Array | null = null;
const subs = new Set<() => void>();
const set = (p: Partial<State>) => { state = { ...state, ...p }; subs.forEach(f => f()); };

/** Manifest goals are encrypted and not in memory right now. */
export const isVaultLocked = () => state.locked && getDB().settings.manifestLock;

export function useVault() { return useSyncExternalStore(cb => { subs.add(cb); return () => subs.delete(cb); }, () => state); }

const b64 = (b: Uint8Array) => btoa(String.fromCharCode(...b));
const unb64 = (s: string) => Uint8Array.from(atob(s), c => c.charCodeAt(0));

async function derive(pin: string, s: Uint8Array): Promise<CryptoKey> {
  const base = await crypto.subtle.importKey('raw', new TextEncoder().encode(pin), 'PBKDF2', false, ['deriveKey']);
  return crypto.subtle.deriveKey({ name: 'PBKDF2', salt: s as BufferSource, iterations: ITER, hash: 'SHA-256' }, base, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
}

async function seal(items: Manifestation[]) {
  if (!key || !salt) return;
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, new TextEncoder().encode(JSON.stringify(items))));
  const blob: Blob = { v: 1, salt: b64(salt), iv: b64(iv), ct: b64(ct) };
  try { localStorage.setItem(VAULT_KEY, JSON.stringify(blob)); } catch { /* storage full */ }
}

// Re-encrypt after every change while unlocked (debounced so typing doesn't thrash crypto).
let pending: number | undefined;
setPersistHook(db => {
  if (!db.settings.manifestLock || !key) return;
  clearTimeout(pending);
  const items = db.manifestations;
  pending = window.setTimeout(() => void seal(items), 250);
});

export const hasVault = () => !!localStorage.getItem(VAULT_KEY);

export async function enableLock(pin: string) {
  salt = crypto.getRandomValues(new Uint8Array(16));
  key = await derive(pin, salt);
  await seal(getDB().manifestations);
  update(d => ({ ...d, settings: { ...d.settings, manifestLock: true } }));
  set({ locked: false, error: null });
  armIdle();
}

export async function unlock(pin: string): Promise<boolean> {
  const raw = localStorage.getItem(VAULT_KEY);
  if (!raw) { set({ locked: false }); return true; }
  try {
    const blob = JSON.parse(raw) as Blob;
    const s = unb64(blob.salt);
    const k = await derive(pin, s);
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: unb64(blob.iv) as BufferSource }, k, unb64(blob.ct) as BufferSource);
    key = k; salt = s;
    const items = JSON.parse(new TextDecoder().decode(plain)) as Manifestation[];
    update(d => ({ ...d, manifestations: items }));
    set({ locked: false, error: null });
    armIdle();
    return true;
  } catch {
    set({ error: 'That PIN didn’t work. Try again.' });
    return false;
  }
}

export function lock() {
  if (!getDB().settings.manifestLock) return;
  key = null;
  update(d => ({ ...d, manifestations: [] }));   // wipe from memory; storage only has ciphertext
  set({ locked: true, error: null });
}

/** Requires the section to be unlocked (we have the key). Writes data back in plain form. */
export function disableLock() {
  if (state.locked) return;
  key = null; salt = null;
  localStorage.removeItem(VAULT_KEY);
  update(d => ({ ...d, settings: { ...d.settings, manifestLock: false } }));
  set({ locked: false });
}

/** Forgotten PIN: the encrypted goals can't be recovered, so they're removed. */
export function resetVault() {
  key = null; salt = null;
  localStorage.removeItem(VAULT_KEY);
  update(d => ({ ...d, manifestations: [], settings: { ...d.settings, manifestLock: false } }));
  set({ locked: false, error: null });
}

// ——— Auto-lock ———
let lastActivity = Date.now();
let idleTimer: number | undefined;
function armIdle() {
  clearInterval(idleTimer);
  idleTimer = window.setInterval(() => {
    const mins = getDB().settings.manifestAutoLock;
    if (!state.locked && getDB().settings.manifestLock && mins > 0 && Date.now() - lastActivity > mins * 60_000) lock();
  }, 10_000);
}
if (typeof window !== 'undefined') {
  for (const ev of ['pointerdown', 'keydown', 'wheel', 'touchstart']) addEventListener(ev, () => { lastActivity = Date.now(); }, { passive: true });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && getDB().settings.manifestLock && getDB().settings.manifestAutoLock === 0) lock();
  });
}

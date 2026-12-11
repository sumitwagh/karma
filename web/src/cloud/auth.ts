import { useSyncExternalStore } from 'react';
import type { Session, User } from '@supabase/supabase-js';
import { getClient, hasStoredSession } from './client';
import { cloudConfigured, siteURL } from './config';
import { deviceId, startSync, wipeLocal } from './sync';

export interface Profile { display_name: string; role: 'user' | 'support' | 'admin'; plan: 'free' | 'pro'; suspended: boolean }
export interface Device { device_id: string; name: string; platform: 'ios' | 'macos' | 'web'; app_version: string; last_seen_at: string; created_at: string }

export interface AuthState {
  ready: boolean;
  user: User | null;
  profile: Profile | null;
  /** Arrived from a password-reset email: show "choose a new password". */
  recovery: boolean;
  /** The sign-in sheet is open. */
  sheet: null | 'signin' | 'signup' | 'forgot';
}

let state: AuthState = { ready: !cloudConfigured || !hasStoredSession(), user: null, profile: null, recovery: false, sheet: null };
const subs = new Set<() => void>();
const set = (p: Partial<AuthState>) => { state = { ...state, ...p }; subs.forEach(f => f()); };
export const getAuth = () => state;
export function useAuth(): AuthState {
  return useSyncExternalStore(cb => { subs.add(cb); return () => { subs.delete(cb); }; }, () => state);
}

export const openAuth = (sheet: AuthState['sheet'] = 'signin') => set({ sheet });
export const closeAuth = () => set({ sheet: null });

let started = false;

/** Called once at startup. Loads the client only if there's a saved session or an auth redirect. */
export function initAuth() {
  if (started || !cloudConfigured) return;
  started = true;
  const fromEmail = /[?&#](code|access_token|error_description|type=recovery)/.test(location.href);
  if (!hasStoredSession() && !fromEmail) { set({ ready: true }); return; }
  void connect();
}

let connected: Promise<void> | null = null;
function connect(): Promise<void> {
  connected ??= (async () => {
    const sb = await getClient();
    sb.auth.onAuthStateChange((event, session) => {
      if (event === 'PASSWORD_RECOVERY') set({ recovery: true });
      // Defer: never await other Supabase calls inside this callback.
      setTimeout(() => void onSession(session, event), 0);
    });
    const { data } = await sb.auth.getSession();
    await onSession(data.session, 'INITIAL_SESSION');
    // Clean auth parameters out of the address bar.
    if (/[?&](code|error_description)=/.test(location.search)) history.replaceState(null, '', location.pathname + location.hash.replace(/^#(access_token|error).*/, ''));
  })();
  return connected;
}

let currentUid: string | null = null;

async function onSession(session: Session | null, event: string) {
  const user = session?.user ?? null;
  if (user && user.id !== currentUid) {
    currentUid = user.id;
    set({ user, ready: true });
    startSync(user.id);
    void loadProfile();
  } else if (!user && currentUid) {
    // Signed out here, elsewhere ("sign out everywhere"), suspended, or deleted.
    const uid = currentUid;
    currentUid = null;
    set({ user: null, profile: null, ready: true });
    await wipeLocal(uid);
  } else {
    set({ user, ready: true });
  }
  if (event === 'USER_UPDATED' && user) set({ user });
  // Sign in with Apple: hand Apple's refresh token to the server so deleting the account
  // can revoke Karma's access to the Apple ID, as Apple requires.
  if (event === 'SIGNED_IN' && session?.provider_refresh_token && user?.app_metadata?.provider === 'apple') {
    const sb = await getClient();
    void sb.functions.invoke('apple-token', { body: { refresh_token: session.provider_refresh_token, client: 'web' } }).catch(() => undefined);
  }
}

export async function loadProfile() {
  const sb = await getClient();
  if (!currentUid) return;
  const { data } = await sb.from('profiles').select('display_name, role, plan, suspended').eq('id', currentUid).maybeSingle();
  if (data) set({ profile: data as Profile });
}

/** Turns Supabase's error messages into something a person can act on. */
export function friendly(e: unknown): string {
  const m = e instanceof Error ? e.message : typeof e === 'object' && e && 'message' in e ? String((e as { message: unknown }).message) : String(e);
  if (/Invalid login credentials/i.test(m)) return 'That email and password don’t match. Try again or reset your password.';
  if (/Email not confirmed/i.test(m)) return 'Please confirm your email first. We sent you a link when you signed up.';
  if (/already registered|already been registered/i.test(m)) return 'An account with this email already exists. Sign in instead.';
  if (/Password should be|weak/i.test(m)) return 'Choose a stronger password: at least 8 characters, mixing letters and numbers.';
  if (/rate limit|too many/i.test(m)) return 'Too many attempts. Please wait a minute and try again.';
  if (/banned|suspended/i.test(m)) return 'This account is suspended. Contact support if you think this is a mistake.';
  if (/fetch|network|Failed to/i.test(m)) return 'You’re offline. Check your connection and try again.';
  if (/same.*password/i.test(m)) return 'Your new password must be different from the old one.';
  return m;
}

export async function signIn(email: string, password: string) {
  const sb = await getClient();
  await connect();
  const { error } = await sb.auth.signInWithPassword({ email: email.trim(), password });
  if (error) throw new Error(friendly(error));
  closeAuth();
}

/** Returns true when the account still has to be confirmed from the email. */
export async function signUp(email: string, password: string, name: string): Promise<boolean> {
  const sb = await getClient();
  await connect();
  const { data, error } = await sb.auth.signUp({
    email: email.trim(), password,
    options: { data: { full_name: name.trim() }, emailRedirectTo: siteURL() },
  });
  if (error) throw new Error(friendly(error));
  if (data.session) { closeAuth(); return false; }
  return true;
}

export async function signInWithApple() {
  const sb = await getClient();
  const { error } = await sb.auth.signInWithOAuth({ provider: 'apple', options: { redirectTo: siteURL() } });
  if (error) throw new Error(friendly(error));
}

export async function sendReset(email: string) {
  const sb = await getClient();
  const { error } = await sb.auth.resetPasswordForEmail(email.trim(), { redirectTo: siteURL() });
  if (error) throw new Error(friendly(error));
}

export async function setNewPassword(password: string) {
  const sb = await getClient();
  const { error } = await sb.auth.updateUser({ password });
  if (error) throw new Error(friendly(error));
  set({ recovery: false });
}

export async function changeEmail(email: string) {
  const sb = await getClient();
  const { error } = await sb.auth.updateUser({ email: email.trim() }, { emailRedirectTo: siteURL() });
  if (error) throw new Error(friendly(error));
}

export async function updateName(name: string) {
  const sb = await getClient();
  if (!currentUid) return;
  const display_name = name.trim().slice(0, 80);
  const { error } = await sb.from('profiles').update({ display_name }).eq('id', currentUid);
  if (error) throw new Error(friendly(error));
  set({ profile: state.profile ? { ...state.profile, display_name } : state.profile });
}

export async function listDevices(): Promise<Device[]> {
  const sb = await getClient();
  const { data, error } = await sb.from('devices').select('device_id, name, platform, app_version, last_seen_at, created_at').order('last_seen_at', { ascending: false });
  if (error) throw new Error(friendly(error));
  return (data ?? []) as Device[];
}

export const thisDevice = () => deviceId();

export async function signOutDevice(id: string) {
  const sb = await getClient();
  const { error } = await sb.rpc('sign_out_device', { p_device: id });
  if (error) throw new Error(friendly(error));
}

/** scope 'local' = this browser, 'others' = every other device, 'global' = everywhere. */
export async function signOut(scope: 'local' | 'others' | 'global' = 'local') {
  const sb = await getClient();
  if (scope === 'others') {
    const { error } = await sb.rpc('sign_out_other_devices', { p_device: deviceId() });
    if (error) throw new Error(friendly(error));
    return;
  }
  // Forget this device on the server, then end the session.
  await sb.rpc('sign_out_device', { p_device: deviceId() }).then(() => undefined, () => undefined);
  await sb.auth.signOut({ scope }).catch(() => undefined);
  {
    const uid = currentUid;
    currentUid = null;
    set({ user: null, profile: null });
    await wipeLocal(uid);
  }
}

/**
 * Permanently deletes the account and everything in it. The Edge Function also revokes
 * Sign in with Apple for accounts that used it; the database function is the fallback.
 */
export async function deleteAccount() {
  const sb = await getClient();
  const uid = currentUid;
  const { error } = await sb.functions.invoke('delete-account', { body: { platform: 'web' } });
  if (error) {
    const { error: e2 } = await sb.rpc('delete_my_account');
    if (e2) throw new Error(friendly(e2));
  }
  await sb.auth.signOut({ scope: 'local' }).catch(() => undefined);
  currentUid = null;
  set({ user: null, profile: null });
  await wipeLocal(uid);
}

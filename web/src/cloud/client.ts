import type { SupabaseClient } from '@supabase/supabase-js';
import { SUPABASE_KEY, SUPABASE_URL, cloudConfigured } from './config';

/**
 * The Supabase client is loaded on demand so the first paint never waits for it.
 * Sessions are kept in localStorage by supabase-js and refreshed automatically.
 */
let client: Promise<SupabaseClient> | null = null;

export function getClient(): Promise<SupabaseClient> {
  if (!cloudConfigured) return Promise.reject(new Error('Cloud sync is not configured'));
  client ??= import('@supabase/supabase-js').then(({ createClient }) =>
    createClient(SUPABASE_URL, SUPABASE_KEY, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'implicit' },
      realtime: { params: { eventsPerSecond: 20 } },
      global: { headers: { 'x-client-info': 'karma-web' } },
    }));
  return client;
}

/** True when a session was saved by a previous visit, so we can show "loading" instead of the sign-in button. */
export function hasStoredSession(): boolean {
  if (!cloudConfigured) return false;
  try {
    const ref = new URL(SUPABASE_URL).hostname.split('.')[0];
    return !!localStorage.getItem(`sb-${ref}-auth-token`);
  } catch { return false; }
}

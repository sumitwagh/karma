import { createClient, type SupabaseClient } from '@supabase/supabase-js';

const url = (import.meta.env.VITE_SUPABASE_URL as string | undefined)?.trim() ?? '';
const key = (import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined)?.trim() ?? '';
export const configured = url.startsWith('https://') && key.length > 20;

/**
 * The portal uses the same public key as the apps. It has no extra power of its own: every
 * read and write below is a database function that checks the caller's role (support =
 * read-only, admin = full) before doing anything, and logs admin actions to an audit trail.
 */
export const sb: SupabaseClient = createClient(url || 'https://invalid.supabase.co', key || 'missing', {
  auth: { persistSession: true, autoRefreshToken: true, storageKey: 'karma-admin-auth', flowType: 'pkce' },
});

export type Role = 'user' | 'support' | 'admin';
export type Plan = 'free' | 'pro';
export interface Series { day: string; n: number }

export interface Overview {
  users_total: number; users_new_7d: number; users_new_30d: number; users_suspended: number;
  active_1d: number; active_7d: number; active_30d: number;
  plans: Record<string, number>; roles: Record<string, number>; providers: Record<string, number>;
  devices: Record<string, number>; records_total: number; records_by_entity: Record<string, number>;
  changes_24h: number; errors_24h: number; signups_30d: Series[]; active_series_30d: Series[];
}

export interface UserRow {
  id: string; email: string; display_name: string; role: Role; plan: Plan; suspended: boolean; provider: string;
  created_at: string; last_sign_in_at: string | null; last_seen_at: string | null; records: number; devices: number; total: number;
}

export interface UserDetail {
  user: {
    id: string; email: string; created_at: string; last_sign_in_at: string | null; email_confirmed_at: string | null; provider: string;
    display_name: string; role: Role; plan: Plan; suspended: boolean; suspended_reason: string | null; last_seen_at: string | null;
  } | null;
  devices: { device_id: string; name: string; platform: string; app_version: string; last_seen_at: string; created_at: string }[];
  records: Record<string, number>;
  activity: { day: string; platform: string; pushes: number; changes: number; conflicts: number; opens: number }[];
  errors: { id: number; platform: string; kind: string; message: string; created_at: string }[];
}

export interface Health {
  database_bytes: number; records_bytes: number; records_rows: number; tombstones: number; realtime_enabled: boolean;
  changes_by_hour: { hour: string; n: number }[];
  pushes_14d: { day: string; pushes: number; changes: number; conflicts: number }[];
  stale_devices: number; errors_by_kind_7d: Record<string, number>;
}

export interface ErrorRow { id: number; user_id: string | null; email: string | null; platform: string; app_version: string; kind: string; message: string; context: Record<string, unknown>; created_at: string; total: number }
export interface AuditRow { id: number; admin_email: string | null; action: string; target_id: string | null; target_email: string | null; details: Record<string, unknown>; created_at: string }

async function call<T>(fn: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await sb.rpc(fn, args);
  if (error) throw new Error(error.message);
  return data as T;
}

export const api = {
  whoami: async (): Promise<{ role: Role; display_name: string } | null> => {
    const { data: u } = await sb.auth.getUser();
    if (!u.user) return null;
    const { data } = await sb.from('profiles').select('role, display_name').eq('id', u.user.id).maybeSingle();
    return (data as { role: Role; display_name: string } | null) ?? null;
  },
  overview: () => call<Overview>('admin_overview'),
  users: (search: string, limit: number, offset: number) => call<UserRow[]>('admin_users', { p_search: search, p_limit: limit, p_offset: offset }),
  user: (id: string) => call<UserDetail>('admin_user_detail', { p_user: id }),
  health: () => call<Health>('admin_sync_health'),
  errors: (platform: string | null, kind: string | null, limit: number, offset: number) =>
    call<ErrorRow[]>('admin_errors', { p_platform: platform, p_kind: kind, p_limit: limit, p_offset: offset }),
  audit: (limit = 200) => call<AuditRow[]>('admin_audit_log', { p_limit: limit }),
  updateUser: (id: string, p: { display_name?: string; role?: Role; plan?: Plan }) =>
    call<void>('admin_update_user', { p_user: id, p_display_name: p.display_name ?? null, p_role: p.role ?? null, p_plan: p.plan ?? null }),
  setSuspended: (id: string, suspended: boolean, reason: string | null) => call<void>('admin_set_suspended', { p_user: id, p_suspended: suspended, p_reason: reason }),
  signOutUser: (id: string) => call<void>('admin_sign_out_user', { p_user: id }),
  /** Through the delete-account function, so the user's files are removed and Apple access is revoked too. */
  deleteUser: async (id: string) => {
    const { data, error } = await sb.functions.invoke('delete-account', { body: { user_id: id } });
    if (error) {
      // Fall back to the database function (no file cleanup) if the Edge Function isn't reachable.
      if (/Failed to send|fetch|network/i.test(error.message)) return call<void>('admin_delete_user', { p_user: id });
      const ctx = (error as { context?: Response }).context;
      const msg = ctx ? ((await ctx.json().catch(() => null)) as { error?: string } | null)?.error : null;
      throw new Error(msg || error.message);
    }
    if (!(data as { deleted?: boolean } | null)?.deleted) throw new Error('The account could not be deleted');
  },
  mediaUsage: (id: string) => call<{ files: number; bytes: number }>('admin_media_usage', { p_user: id }),
};

// ——— Formatting ———
export const fmtNum = (n: number | null | undefined) => (n ?? 0).toLocaleString();
export const fmtBytes = (b: number) => b < 1024 ? `${b} B` : b < 1048576 ? `${(b / 1024).toFixed(1)} KB` : b < 1073741824 ? `${(b / 1048576).toFixed(1)} MB` : `${(b / 1073741824).toFixed(2)} GB`;
export function ago(t: string | null | undefined): string {
  if (!t) return 'never';
  const s = (Date.now() - Date.parse(t)) / 1000;
  if (s < 60) return 'just now';
  if (s < 3600) return `${Math.round(s / 60)} min ago`;
  if (s < 86400) return `${Math.round(s / 3600)} h ago`;
  if (s < 30 * 86400) return `${Math.round(s / 86400)} d ago`;
  return new Date(t).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
}
export const fmtDate = (t: string | null | undefined) => t ? new Date(t).toLocaleString(undefined, { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—';

/**
 * Cloud configuration. Both values are public by design (the publishable key only allows
 * what Row Level Security permits), but they live in environment variables so each
 * deployment can point at its own Supabase project. Without them the app runs fully
 * offline in guest mode.
 */
export const SUPABASE_URL = (import.meta.env.VITE_SUPABASE_URL as string | undefined)?.trim() ?? '';
export const SUPABASE_KEY = (import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined)?.trim() ?? '';
export const cloudConfigured = SUPABASE_URL.startsWith('https://') && SUPABASE_KEY.length > 20;

/** Sign in with Apple on the web needs an Apple Services ID configured in Supabase. */
export const appleOnWeb = (import.meta.env.VITE_AUTH_APPLE as string | undefined) === '1';

export const APP_VERSION = '1.0.0';

/** Where account emails (confirmation, password reset) send people back to. */
export const siteURL = () => `${location.origin}/`;

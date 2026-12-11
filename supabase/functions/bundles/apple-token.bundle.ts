// Single-file bundle for the Supabase dashboard editor (generated from index.ts + _shared/common.ts).
// Shared helpers for Karma's Edge Functions.
import { createClient, type SupabaseClient, type User } from "npm:@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "npm:jose@5.9.6";

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

/** The server-side key: the legacy service-role key, or the new default secret key (2027+). */
function serverKey(): string {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}") as Record<string, string>;
    return keys.default ?? Object.values(keys)[0] ?? "";
  } catch { return ""; }
}

/** Service-role client: bypasses RLS. Never exposed to apps. */
export function admin(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, serverKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** The signed-in caller, verified from their access token. */
export async function caller(req: Request): Promise<User | null> {
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const { data, error } = await admin().auth.getUser(token);
  return error ? null : data.user;
}

// ——— Sign in with Apple (server-to-server) ———

export interface AppleConfig { teamId: string; keyId: string; privateKey: string; bundleId: string; servicesId: string }

export function appleConfig(): AppleConfig | null {
  const teamId = Deno.env.get("APPLE_TEAM_ID") ?? "";
  const keyId = Deno.env.get("APPLE_KEY_ID") ?? "";
  const privateKey = (Deno.env.get("APPLE_PRIVATE_KEY") ?? "").replace(/\\n/g, "\n");
  if (!teamId || !keyId || !privateKey.includes("PRIVATE KEY")) return null;
  return {
    teamId, keyId, privateKey,
    bundleId: Deno.env.get("APPLE_BUNDLE_ID") ?? "com.sumitwagh.steady",
    servicesId: Deno.env.get("APPLE_SERVICES_ID") ?? "",
  };
}

/** Apple's "client secret": a short-lived ES256 JWT signed with the Sign in with Apple key. */
export async function appleClientSecret(cfg: AppleConfig, clientId: string): Promise<string> {
  const key = await importPKCS8(cfg.privateKey, "ES256");
  const now = Math.floor(Date.now() / 1000);
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: cfg.keyId })
    .setIssuer(cfg.teamId)
    .setIssuedAt(now)
    .setExpirationTime(now + 300)
    .setAudience("https://appleid.apple.com")
    .setSubject(clientId)
    .sign(key);
}

export async function appleForm(path: "token" | "revoke", body: Record<string, string>): Promise<Response> {
  return await fetch(`https://appleid.apple.com/auth/${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(body),
  });
}

// Stores Apple's refresh token for a user who signed in with Apple, so that account
// deletion can revoke it (App Store Review Guideline 5.1.1(v)).
//
// Body: { code: string, client: "ios" | "macos" }      — native: one-time authorization code
//    or { refresh_token: string, client: "web" }         — web: token returned after OAuth

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const user = await caller(req);
  if (!user) return json({ error: "Not signed in" }, 401);

  let body: { code?: string; refresh_token?: string; client?: string };
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON" }, 400); }

  const cfg = appleConfig();
  const web = body.client === "web";
  const clientId = web ? (cfg?.servicesId ?? "") : (cfg?.bundleId ?? "com.sumitwagh.steady");

  let refresh = typeof body.refresh_token === "string" ? body.refresh_token : "";

  if (!refresh && typeof body.code === "string" && body.code) {
    if (!cfg) return json({ stored: false, reason: "apple_not_configured" });
    const res = await appleForm("token", {
      client_id: clientId,
      client_secret: await appleClientSecret(cfg, clientId),
      code: body.code,
      grant_type: "authorization_code",
    });
    const out = await res.json().catch(() => ({}));
    if (!res.ok || !out.refresh_token) {
      return json({ stored: false, reason: "exchange_failed", detail: out.error ?? res.status }, 502);
    }
    refresh = out.refresh_token;
  }
  if (!refresh) return json({ error: "Send code or refresh_token" }, 400);

  const { error } = await admin().from("apple_tokens").upsert({
    user_id: user.id, refresh_token: refresh, client_id: clientId || "web", updated_at: new Date().toISOString(),
  });
  if (error) return json({ error: error.message }, 500);
  return json({ stored: true });
});

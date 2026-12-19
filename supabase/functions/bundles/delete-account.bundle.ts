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

// Permanently deletes an account and all of its data.
//
// Called by a user for their own account (in-app "Delete account"), or by an admin from the
// admin portal with { user_id } for someone else's.
//
// 1. If the account used Sign in with Apple, revoke Karma's access with Apple
//    (App Store Review Guideline 5.1.1(v)). Uses a fresh authorization code from the app
//    when given one, otherwise the refresh token stored at sign-in.
// 2. Remove the account's files (vision board pictures, book covers) from Storage.
// 3. Delete the auth user. Records, devices, activity, profile and tokens are removed by
//    ON DELETE CASCADE.
//
// Body (optional): { apple_code?: string, platform?: "ios" | "macos" | "web", user_id?: string }

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const me = await caller(req);
  if (!me) return json({ error: "Not signed in" }, 401);

  let body: { apple_code?: string; platform?: string; user_id?: string } = {};
  try { body = await req.json(); } catch { /* empty body is fine */ }

  const db = admin();

  // An admin deleting someone else's account.
  let user = me;
  const byAdmin = !!body.user_id && body.user_id !== me.id;
  if (byAdmin) {
    const { data: prof } = await db.from("profiles").select("role, suspended").eq("id", me.id).maybeSingle();
    if (prof?.role !== "admin" || prof?.suspended) return json({ error: "Only admins can delete other accounts" }, 403);
    const { data: target, error: findErr } = await db.auth.admin.getUserById(body.user_id!);
    if (findErr || !target?.user) return json({ error: "No such user" }, 404);
    user = target.user;
    body.apple_code = undefined;            // only the account owner can supply a fresh Apple code
  }
  let appleRevoked: boolean | null = null;
  const usesApple = (user.app_metadata?.providers ?? [user.app_metadata?.provider]).includes("apple");

  if (usesApple) {
    appleRevoked = false;
    const cfg = appleConfig();
    if (cfg) {
      try {
        let token = "";
        let clientId = "";
        let hint: "refresh_token" | "access_token" = "refresh_token";

        if (body.apple_code) {
          // A fresh code from the app (it asks the user to confirm with Apple before deleting).
          clientId = body.platform === "web" ? cfg.servicesId : cfg.bundleId;
          const res = await appleForm("token", {
            client_id: clientId, client_secret: await appleClientSecret(cfg, clientId),
            code: body.apple_code, grant_type: "authorization_code",
          });
          const out = await res.json().catch(() => ({}));
          token = out.refresh_token ?? out.access_token ?? "";
          hint = out.refresh_token ? "refresh_token" : "access_token";
        }
        if (!token) {
          const { data } = await db.from("apple_tokens").select("refresh_token, client_id").eq("user_id", user.id).maybeSingle();
          token = data?.refresh_token ?? "";
          clientId = data?.client_id === "web" ? cfg.servicesId : (data?.client_id ?? cfg.bundleId);
          hint = "refresh_token";
        }
        if (token && clientId) {
          const res = await appleForm("revoke", {
            client_id: clientId, client_secret: await appleClientSecret(cfg, clientId),
            token, token_type_hint: hint,
          });
          appleRevoked = res.ok;
        }
      } catch (e) {
        console.error("Apple revoke failed", e);
      }
    }
  }

  // Files under the user's folder in Storage (pictures and covers).
  let filesRemoved = 0;
  try {
    for (;;) {
      const { data: files } = await db.storage.from("media").list(user.id, { limit: 1000 });
      if (!files?.length) break;
      const paths = files.map((f) => `${user.id}/${f.name}`);
      const { error: rmErr } = await db.storage.from("media").remove(paths);
      if (rmErr) { console.error("Storage cleanup failed", rmErr.message); break; }
      filesRemoved += paths.length;
      if (files.length < 1000) break;
    }
  } catch (e) {
    console.error("Storage cleanup failed", e);
  }

  // Record the deletion for the admin audit trail. Self-deletions keep no personal data.
  await db.from("admin_audit").insert(byAdmin
    ? { admin_id: me.id, action: "delete_user", target_id: null,
        details: { email: user.email ?? null, apple_revoked: appleRevoked, files_removed: filesRemoved } }
    : { admin_id: null, action: "self_delete", target_id: null,
        details: { platform: body.platform ?? "unknown", apple_revoked: appleRevoked, files_removed: filesRemoved } });

  const { error } = await db.auth.admin.deleteUser(user.id);
  if (error) return json({ error: error.message }, 500);
  return json({ deleted: true, apple_revoked: appleRevoked });
});

// Permanently deletes the caller's account and all of their data.
//
// 1. If the account used Sign in with Apple, revoke Karma's access with Apple
//    (App Store Review Guideline 5.1.1(v)). Uses a fresh authorization code from the app
//    when given one, otherwise the refresh token stored at sign-in.
// 2. Delete the auth user. Records, devices, activity, profile and tokens are removed by
//    ON DELETE CASCADE.
//
// Body (optional): { apple_code?: string, platform?: "ios" | "macos" | "web" }
import { admin, appleClientSecret, appleConfig, appleForm, caller, cors, json } from "../_shared/common.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const user = await caller(req);
  if (!user) return json({ error: "Not signed in" }, 401);

  let body: { apple_code?: string; platform?: string } = {};
  try { body = await req.json(); } catch { /* empty body is fine */ }

  const db = admin();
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

  // Record the deletion (no personal data beyond the platform) for the admin audit trail.
  await db.from("admin_audit").insert({
    admin_id: null, action: "self_delete", target_id: null,
    details: { platform: body.platform ?? "unknown", apple_revoked: appleRevoked },
  });

  const { error } = await db.auth.admin.deleteUser(user.id);
  if (error) return json({ error: error.message }, 500);
  return json({ deleted: true, apple_revoked: appleRevoked });
});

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
import { admin, appleClientSecret, appleConfig, appleForm, caller, cors, json } from "../_shared/common.ts";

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

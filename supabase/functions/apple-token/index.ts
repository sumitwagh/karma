// Stores Apple's refresh token for a user who signed in with Apple, so that account
// deletion can revoke it (App Store Review Guideline 5.1.1(v)).
//
// Body: { code: string, client: "ios" | "macos" }      — native: one-time authorization code
//    or { refresh_token: string, client: "web" }         — web: token returned after OAuth
import { admin, appleClientSecret, appleConfig, appleForm, caller, cors, json } from "../_shared/common.ts";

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

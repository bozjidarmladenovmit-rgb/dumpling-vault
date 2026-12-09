// MIT Medical Group · Имплантологија — испраќање извештај по е-пошта преку Resend.
// Ја повикува само најавен администратор (проверка преку табелата public.admins).
// Тајни во Supabase → Edge Functions → Secrets:
//   RESEND_API_KEY  (задолжително)  — клуч од resend.com → API Keys
//   RESEND_FROM     (опционално)    — пр. "MIT Medical Group <izvestai@vasiot-domen.mk>" по потврда на домен
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const isEmail = (s: unknown) => typeof s === "string" && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(s) && s.length < 255;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  try {
    // 1. Само администратор
    const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    // тајниот клуч на проектот: стар назив (service_role) или нов (SUPABASE_SECRET_KEYS)
    let secret = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!secret) { try { const k = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}"); secret = k.default ?? Object.values(k)[0] as string; } catch { /* нема */ } }
    if (!secret) return json({ error: "server", detail: "нема таен клуч на проектот" }, 500);
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, secret);
    const { data: u } = await admin.auth.getUser(jwt);
    if (!u?.user) return json({ error: "not_admin" }, 401);
    const { data: row } = await admin.from("admins").select("user_id").eq("user_id", u.user.id).maybeSingle();
    if (!row) return json({ error: "not_admin" }, 403);

    // 2. Проверка на податоците
    const { to, subject, html, attachments = [] } = await req.json();
    if (!Array.isArray(to) || !to.length || to.length > 10 || !to.every(isEmail)) return json({ error: "bad_request", detail: "to" }, 400);
    if (typeof subject !== "string" || !subject || subject.length > 300) return json({ error: "bad_request", detail: "subject" }, 400);
    if (typeof html !== "string" || html.length > 2_000_000) return json({ error: "bad_request", detail: "html" }, 400);
    if (!Array.isArray(attachments) || attachments.length > 5 ||
        !attachments.every((a) => typeof a?.filename === "string" && typeof a?.content === "string" && a.content.length < 5_000_000))
      return json({ error: "bad_request", detail: "attachments" }, 400);

    // 3. Испраќање
    const key = Deno.env.get("RESEND_API_KEY");
    if (!key) return json({ error: "resend", detail: "RESEND_API_KEY не е поставен" }, 500);
    const r = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from: Deno.env.get("RESEND_FROM") ?? "MIT Medical Group <onboarding@resend.dev>",
        to, subject, html,
        attachments: attachments.map((a: { filename: string; content: string }) => ({ filename: a.filename, content: a.content })),
      }),
    });
    const out = await r.json().catch(() => ({}));
    if (!r.ok) return json({ error: "resend", detail: out?.message ?? `HTTP ${r.status}` }, 502);
    return json({ id: out.id });
  } catch (e) {
    return json({ error: "server", detail: String(e) }, 500);
  }
});

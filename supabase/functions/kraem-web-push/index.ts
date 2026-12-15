import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS"
};

function jsonRes(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" }
  });
}

async function getOrCreateVapidConfig(admin: ReturnType<typeof createClient>) {
  const { data: existing, error: selErr } = await admin
    .from("erp_push_config")
    .select("vapid_public_key, vapid_private_key, vapid_subject")
    .eq("id", 1)
    .maybeSingle();

  if (existing && existing.vapid_public_key && existing.vapid_private_key) {
    return existing;
  }
  if (selErr) {
    console.warn("erp_push_config read warning:", selErr.message);
  }

  const keys = webpush.generateVAPIDKeys();
  const row = {
    id: 1,
    vapid_public_key: keys.publicKey,
    vapid_private_key: keys.privateKey,
    vapid_subject: "mailto:notificaciones@kraem.mx"
  };

  const { error: insErr } = await admin
    .from("erp_push_config")
    .upsert(row, { onConflict: "id" });

  if (insErr) {
    throw new Error("No se pudieron guardar llaves VAPID: " + insErr.message);
  }
  return row;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { status: 200, headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return jsonRes({ ok: false, error: "Method not allowed" }, 405);
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const authHeader = req.headers.get("Authorization") ?? "";

    if (!authHeader) {
      return jsonRes({ ok: false, error: "Missing Authorization header" }, 401);
    }

    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } }
    });
    const { data: userData, error: userErr } = await userClient.auth.getUser();
    if (userErr || !userData?.user) {
      return jsonRes({ ok: false, error: "Unauthorized" }, 401);
    }

    const caller = userData.user;
    const admin = createClient(supabaseUrl, serviceKey);
    const body = await req.json().catch(() => ({}));
    const action = String(body?.action || "public-key");
    const cfg = await getOrCreateVapidConfig(admin);

    if (action === "public-key") {
      return jsonRes({ ok: true, publicKey: cfg.vapid_public_key });
    }

    webpush.setVapidDetails(cfg.vapid_subject, cfg.vapid_public_key, cfg.vapid_private_key);

    if (action === "test") {
      const { data: subs, error: subErr } = await admin
        .from("erp_push_subscriptions")
        .select("id, endpoint, p256dh, auth_key")
        .eq("user_id", caller.id)
        .eq("active", true);

      if (subErr) throw subErr;
      if (!subs || !subs.length) {
        return jsonRes({ ok: true, sent: 0, failed: 0, total: 0, message: "Sin suscripciones activas para tu usuario." });
      }

      const payload = JSON.stringify({
        title: "🔔 Push KRAEM ERP Activo",
        body: "Recibirás llamadas, tareas y recordatorios aunque la app esté cerrada.",
        url: "./dashboard.html",
        tag: "kraem-push-test",
        requireInteraction: false
      });

      const expiredIds: number[] = [];
      let sent = 0;
      let failed = 0;
      await Promise.allSettled(
        subs.map(async (s) => {
          try {
            await webpush.sendNotification(
              { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth_key } },
              payload,
              { TTL: 120 }
            );
            sent++;
          } catch (err: unknown) {
            failed++;
            const status = (err as { statusCode?: number })?.statusCode;
            if (status === 404 || status === 410) expiredIds.push(s.id);
          }
        })
      );

      if (expiredIds.length) {
        await admin.from("erp_push_subscriptions").delete().in("id", expiredIds);
      }
      return jsonRes({ ok: true, sent, failed, total: subs.length, cleaned: expiredIds.length });
    }

    if (action === "send") {
      const targets = body?.targets;
      const notifyValidators = Boolean(body?.notifyValidators);
      const excludeSender = body?.excludeSender !== false;

      const userIds = new Set<string>();
      const empIds = new Set<string>();
      const emails = new Set<string>();

      if (Array.isArray(targets)) {
        for (const t of targets) {
          if (!t || typeof t !== "object") continue;
          if (t.user_id) userIds.add(String(t.user_id));
          if (t.empleado_id) empIds.add(String(t.empleado_id));
          if (t.email) emails.add(String(t.email).trim().toLowerCase());
        }
      }

      if (notifyValidators) {
        const { data: profs } = await admin
          .from("user_profiles")
          .select("user_id, role")
          .eq("active", true);
        for (const p of profs || []) {
          if (p.user_id && /(SUPERADMIN|ADMIN|DIRECCION|DIRECTOR|GERENTE|GER_|CALIDAD)/i.test(String(p.role || ""))) {
            userIds.add(String(p.user_id));
          }
        }
      }

      const { data: allSubs, error: subErr } = await admin
        .from("erp_push_subscriptions")
        .select("id, user_id, empleado_id, email, endpoint, p256dh, auth_key")
        .eq("active", true);

      if (subErr) throw subErr;

      const seenEndpoint = new Set<string>();
      const matched = (allSubs || []).filter((s) => {
        if (!s.endpoint || seenEndpoint.has(s.endpoint)) return false;
        if (excludeSender && s.user_id === caller.id) return false;

        let match = false;
        if (targets === "ALL") {
          match = true;
        } else {
          if (s.user_id && userIds.has(String(s.user_id))) match = true;
          if (s.empleado_id && empIds.has(String(s.empleado_id))) match = true;
          if (s.email && emails.has(String(s.email).trim().toLowerCase())) match = true;
        }
        if (match) seenEndpoint.add(s.endpoint);
        return match;
      });

      if (!matched.length) {
        return jsonRes({ ok: true, sent: 0, failed: 0, cleaned: 0 });
      }

      const pushPayload = JSON.stringify({
        title: String(body?.title || "KRAEM ERP"),
        body: String(body?.body || ""),
        url: String(body?.url || "./dashboard.html"),
        tag: String(body?.tag || ("kraem-push-" + Date.now())),
        requireInteraction: Boolean(body?.requireInteraction),
        vibrate: Array.isArray(body?.vibrate) ? body.vibrate : [220, 100, 220]
      });

      const expiredIds: number[] = [];
      let sent = 0;
      let failed = 0;
      await Promise.allSettled(
        matched.map(async (s) => {
          try {
            await webpush.sendNotification(
              { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth_key } },
              pushPayload,
              { TTL: 300 }
            );
            sent++;
          } catch (err: unknown) {
            failed++;
            const status = (err as { statusCode?: number })?.statusCode;
            if (status === 404 || status === 410) expiredIds.push(s.id);
          }
        })
      );

      if (expiredIds.length) {
        await admin.from("erp_push_subscriptions").delete().in("id", expiredIds);
      }

      return jsonRes({ ok: true, sent, failed, cleaned: expiredIds.length });
    }

    return jsonRes({ ok: false, error: `Acción desconocida: ${action}` }, 400);
  } catch (err) {
    console.error("kraem-web-push error:", err);
    return jsonRes({ ok: false, error: err instanceof Error ? err.message : String(err) }, 500);
  }
});

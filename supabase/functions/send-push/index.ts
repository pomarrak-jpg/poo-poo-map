// Sends Poop Map notifications through Apple Push (APNs).
//
// Called by the database:
//   { "id": "<notification id>" }  right after a notification row is created
//   { "resend": true }             every 10 minutes, to nudge once more about anything
//                                   still unseen after an hour
//
// Needs these Edge Function secrets (from the Apple Developer account that ships the app):
//   APNS_KEY_P8     contents of the .p8 key file (Keys → Apple Push Notifications service)
//   APNS_KEY_ID     that key's 10-character Key ID
//   APNS_TEAM_ID    the Apple team ID
//   APNS_BUNDLE_ID  the app's bundle ID, e.g. com.malcolmmcdonald.poopmap
// Until they're set, this does nothing (and says so).
//
// It doesn't need a login: each notification can only be sent once (plus one resend),
// so calling it again can't spam anyone.

import { createClient } from "jsr:@supabase/supabase-js@2";

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

type Notification = {
  id: string;
  recipient_id: string;
  actor_id: string;
  kind: "poop" | "reaction" | "comment" | "reply";
  post_id: string | null;
  comment_id: string | null;
  emoji: string | null;
  push_count: number;
};

const TYPE_EMOJI: Record<string, string> = {
  long: "🐍", short: "🤏", pebbles: "🪨", solid: "💩", soft: "🍦", mushy: "🥣", liquid: "💦",
};

Deno.serve(async (req) => {
  const body = await req.json().catch(() => ({}));
  const now = new Date();

  // Claim the notifications to send, so each one goes out at most once (+ one resend).
  let rows: Notification[] = [];
  let isResend = false;
  if (typeof body.id === "string") {
    const { data } = await supabase
      .from("notifications")
      .update({ push_count: 1, last_pushed_at: now.toISOString() })
      .eq("id", body.id)
      .eq("push_count", 0)
      .select("*");
    rows = data ?? [];
  } else if (body.resend === true) {
    isResend = true;
    const { data } = await supabase
      .from("notifications")
      .update({ push_count: 2, last_pushed_at: now.toISOString() })
      .is("seen_at", null)
      .eq("push_count", 1)
      .lt("created_at", new Date(now.getTime() - 60 * 60 * 1000).toISOString())
      .gt("created_at", new Date(now.getTime() - 24 * 60 * 60 * 1000).toISOString())
      .select("*");
    rows = data ?? [];
  }
  if (rows.length === 0) return json({ sent: 0 });

  const jwt = await apnsToken();
  const topic = Deno.env.get("APNS_BUNDLE_ID");
  if (!jwt || !topic) return json({ skipped: "APNs secrets not set yet", claimed: rows.length });

  let sent = 0;
  for (const n of rows) {
    const message = await describe(n, isResend);
    if (!message) continue;

    const { data: tokens } = await supabase
      .from("device_tokens")
      .select("token, environment")
      .eq("user_id", n.recipient_id);

    for (const t of tokens ?? []) {
      const host = t.environment === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
      const res = await fetch(`https://${host}/3/device/${t.token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${jwt}`,
          "apns-topic": topic,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "content-type": "application/json",
        },
        body: JSON.stringify({
          aps: { alert: { title: message.title, body: message.body }, sound: "default" },
          post_id: n.post_id,
          kind: n.kind,
        }),
      });
      if (res.ok) {
        sent++;
      } else {
        const reason = await res.text();
        // The phone uninstalled the app or the token expired: forget it.
        if (res.status === 410 || reason.includes("BadDeviceToken") || reason.includes("Unregistered")) {
          await supabase.from("device_tokens").delete().eq("token", t.token);
        }
        console.error("APNs", res.status, reason);
      }
    }
  }
  return json({ sent, notifications: rows.length });
});

/** The title and body people see, e.g. "@malcolmpoos commented 💬" / "good poo". */
async function describe(n: Notification, isResend: boolean) {
  const { data: actor } = await supabase.from("profiles").select("username").eq("id", n.actor_id).single();
  const who = actor ? `@${actor.username}` : "A friend";
  const again = isResend ? "👀 " : "";

  switch (n.kind) {
    case "poop": {
      const { data: post } = await supabase
        .from("posts").select("poop_types, place_name, rating").eq("id", n.post_id).single();
      const emojis = ((post?.poop_types ?? []) as string[]).slice(0, 2).map((t) => TYPE_EMOJI[t] ?? "💩").join("");
      const parts = [post?.rating ? `${post.rating} tier` : null, post?.place_name].filter(Boolean);
      return {
        title: `${again}${who} just pooped ${emojis || "💩"}`,
        body: parts.length ? parts.join(" · ") : "Go see it on the map 🗺️",
      };
    }
    case "reaction":
      return { title: `${again}${who} reacted ${n.emoji ?? ""}`, body: "to your poop" };
    case "comment":
    case "reply": {
      const { data: comment } = await supabase.from("comments").select("body").eq("id", n.comment_id).single();
      return {
        title: `${again}${who} ${n.kind === "reply" ? "replied to you" : "commented"} 💬`,
        body: comment?.body ?? "",
      };
    }
  }
}

// APNs login token (ES256 JWT), reused for 50 minutes as Apple asks.
let cached: { token: string; at: number } | null = null;

async function apnsToken(): Promise<string | null> {
  const p8 = Deno.env.get("APNS_KEY_P8");
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  if (!p8 || !keyId || !teamId) return null;
  if (cached && Date.now() - cached.at < 50 * 60 * 1000) return cached.token;

  const pem = p8.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);

  const header = b64url(new TextEncoder().encode(JSON.stringify({ alg: "ES256", kid: keyId })));
  const claims = b64url(new TextEncoder().encode(JSON.stringify({ iss: teamId, iat: Math.floor(Date.now() / 1000) })));
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const token = `${header}.${claims}.${b64url(new Uint8Array(signature))}`;
  cached = { token, at: Date.now() };
  return token;
}

function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function json(data: unknown) {
  return new Response(JSON.stringify(data), { headers: { "content-type": "application/json" } });
}

// Sends notifications for one confirmed traffic report: to phones through
// Firebase, and to browsers through their own push services.
//
// POST is called by the database (see the traffic_notifications migration)
// with a random id that works once. Anyone can call this address, but without
// such an id claim_push() returns nothing, so nothing is sent. That is why it
// is deployed without JWT verification.
// GET returns the public key that a browser needs to subscribe.
import { JWT } from "npm:google-auth-library@10";
import webpush from "npm:web-push@3";
import { buildMessage, buildText, type Push, secondsLeft } from "./message.ts";

type Browser = { endpoint: string; keys: { p256dh: string; auth: string } };
type Keys = { publicKey: string; privateKey: string };

const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const url = Deno.env.get("SUPABASE_URL")!;
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "*, authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};

/** Calls a database function that only this server may use. */
async function rpc(name: string, args: unknown) {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const response = await fetch(`${url}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(args),
  });
  if (!response.ok) throw new Error(`${name} failed: ${response.status}`);
  const text = await response.text();
  return text ? JSON.parse(text) : null;
}

async function toPhones(push: Push) {
  // The Firebase key lives only in this function's secrets.
  const secret = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!secret) return "not set up";

  const account = JSON.parse(secret);
  const { token } = await new JWT({
    email: account.client_email,
    key: account.private_key,
    scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
  }).getAccessToken();
  const sent = await fetch(
    `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(buildMessage(push)),
    },
  );
  if (!sent.ok) throw new Error(`Firebase: ${sent.status} ${await sent.text()}`);
  return "sent";
}

async function toBrowsers(push: Push, browsers: Browser[]) {
  if (browsers.length === 0) return "none";
  const keys: Keys = await rpc("web_push_keys", {});
  const gone: string[] = [];
  let sent = 0;

  const send = async (browser: Browser) => {
    const request = webpush.generateRequestDetails(
      browser,
      JSON.stringify(buildText(push)),
      { TTL: secondsLeft(push), urgency: "high", vapidDetails: { subject: url, ...keys } },
    );
    const { "Content-Length": _, ...headers } = request.headers;
    const response = await fetch(request.endpoint, {
      method: "POST",
      headers: headers as Record<string, string>,
      body: request.body,
      redirect: "manual",
    });
    await response.body?.cancel();
    if (response.ok) sent++;
    else if (response.status === 404 || response.status === 410) gone.push(browser.endpoint);
    else console.error("A push service refused the message", response.status);
  };
  for (let i = 0; i < browsers.length; i += 50) {
    await Promise.allSettled(browsers.slice(i, i + 50).map(send));
  }
  if (gone.length > 0) await rpc("drop_web_push", { p_endpoints: gone });
  return `${sent} of ${browsers.length}`;
}

Deno.serve(async (req) => {
  try {
    if (req.method === "OPTIONS") return new Response(null, { headers: cors });
    if (req.method === "GET") {
      const keys: Keys = await rpc("web_push_keys", {}) ??
        await rpc("web_push_keys", { p_new: webpush.generateVAPIDKeys() });
      return Response.json({ publicKey: keys.publicKey }, { headers: cors });
    }

    const id = (await req.json().catch(() => null))?.id;
    if (typeof id !== "string" || !uuid.test(id)) {
      return new Response("Bad request", { status: 400 });
    }
    const [push] = await rpc("claim_push", { p_id: id });
    if (!push) return new Response("Nothing to send");

    const [phones, browsers] = await Promise.allSettled([
      toPhones(push),
      toBrowsers(push, push.browsers),
    ]);
    for (const r of [phones, browsers]) {
      if (r.status === "rejected") console.error(String(r.reason));
    }
    const text = (r: PromiseSettledResult<string>) =>
      r.status === "fulfilled" ? r.value : "failed";
    return new Response(`Phones: ${text(phones)}. Browsers: ${text(browsers)}.`);
  } catch (e) {
    console.error(String(e));
    return new Response("Error", { status: 500, headers: cors });
  }
});

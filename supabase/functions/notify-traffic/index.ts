// Sends a Firebase notification for one confirmed traffic report.
//
// Called by the database (see the traffic_notifications migration) with a
// random id that works once. Anyone can call this address, but without such
// an id claim_push() returns nothing, so nothing is sent. That is why it is
// deployed without JWT verification.
import { JWT } from "npm:google-auth-library@10";
import { buildMessage, type Push } from "./message.ts";

const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

Deno.serve(async (req) => {
  // The Firebase key lives only in this function's secrets.
  const secret = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!secret) return new Response("Firebase is not set up", { status: 503 });

  const id = (await req.json().catch(() => null))?.id;
  if (typeof id !== "string" || !uuid.test(id)) {
    return new Response("Bad request", { status: 400 });
  }

  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const claim = await fetch(`${Deno.env.get("SUPABASE_URL")}/rest/v1/rpc/claim_push`, {
    method: "POST",
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ p_id: id }),
  });
  if (!claim.ok) {
    console.error("claim_push failed", claim.status);
    return new Response("Error", { status: 500 });
  }
  const [push] = (await claim.json()) as Push[];
  if (!push) return new Response("Nothing to send");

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
  if (!sent.ok) {
    console.error("Firebase refused the message", sent.status, await sent.text());
    return new Response("Error", { status: 502 });
  }
  return new Response("Sent");
});

// アプリだけが使う窓口。専用URLを作る・作り直す・消す、届いた予定を受け取る。
import { db, findConnector, hash, newSecret } from "../_shared/db.ts";
import { isTimeZone } from "../_shared/plans.ts";

const MAX_NEW_PER_DAY = 1000;
const DAY = 86_400_000;
/** 予定と記録の写しだけは大きい。ほかの用事は小さく切る。 */
const MAX_BODY = 10_000;
const MAX_SHARE = 600_000;

const reply = (body: unknown, status = 200) => Response.json(body, { status });
const urlFor = (token: string) => `${Deno.env.get("SUPABASE_URL")}/functions/v1/mcp/${token}`;
const ago = (days: number) => new Date(Date.now() - days * DAY).toISOString();

function must<T>(result: { data: T; error: unknown }): T {
  if (result.error) throw result.error;
  return result.data;
}

function readProfile(body: Record<string, unknown>) {
  const { timeZone, goalMinutes } = body;
  if (!isTimeZone(timeZone) || !Number.isInteger(goalMinutes) || (goalMinutes as number) < 0 || (goalMinutes as number) > 1439) return null;
  return { time_zone: timeZone, goal_minutes: goalMinutes as number };
}

async function create(body: Record<string, unknown>) {
  const profile = readProfile(body);
  if (!profile) return reply({ error: "bad_request" }, 400);
  // 半年開かれていない受付は、残さず片づける
  must(await db.from("connectors").delete().lt("last_seen_at", ago(180)));
  const { count, error } = await db.from("connectors").select("id", { count: "exact", head: true }).gte("created_at", ago(1));
  if (error) throw error;
  if ((count ?? 0) >= MAX_NEW_PER_DAY) return reply({ error: "busy" }, 429);
  const token = newSecret();
  const deviceKey = newSecret();
  must(await db.from("connectors").insert({ ...profile, url_token_hash: await hash(token), device_key_hash: await hash(deviceKey) }));
  return reply({ url: urlFor(token), deviceKey });
}

Deno.serve(async (request) => {
  try {
    if (request.method !== "POST") return reply({ error: "method" }, 405);
    const raw = await request.text();
    if (raw.length > MAX_SHARE) return reply({ error: "too_large" }, 413);
    let body: Record<string, unknown>;
    try {
      body = JSON.parse(raw);
    } catch {
      return reply({ error: "bad_request" }, 400);
    }
    if (typeof body !== "object" || body === null) return reply({ error: "bad_request" }, 400);
    if (body.action !== "share" && raw.length > MAX_BODY) return reply({ error: "too_large" }, 413);
    if (body.action === "create") return await create(body);

    const connector = await findConnector("device_key_hash", request.headers.get("x-device-key") ?? "");
    if (!connector) return reply({ error: "unknown_device" }, 401);

    switch (body.action) {
      case "pull": {
        const profile = readProfile(body);
        if (!profile) return reply({ error: "bad_request" }, 400);
        must(await db.from("connectors").update({ ...profile, last_seen_at: new Date().toISOString() }).eq("id", connector.id));
        const batches = must(await db.from("connector_batches").select("id, plans, replaces_days").eq("connector_id", connector.id).order("created_at"))!;
        // 時刻なしの予定を知らない前の版には、渡さずに待たせておく
        const knowsTimeless = Number(body.version) >= 2;
        const ready = batches.filter((b) => knowsTimeless || !b.plans.some((plan: { timeless?: boolean }) => plan.timeless));
        return reply({ batches: ready.map((b) => ({ id: b.id, plans: b.plans, replacesDays: b.replaces_days })) });
      }
      case "ack": {
        const ids = body.ids;
        if (!Array.isArray(ids) || ids.length > 100 || !ids.every((id) => typeof id === "string" && /^[0-9a-f-]{36}$/i.test(id))) {
          return reply({ error: "bad_request" }, 400);
        }
        must(await db.from("connector_batches").delete().eq("connector_id", connector.id).in("id", ids));
        return reply({ ok: true });
      }
      case "share": {
        // data が null なら、AIに見せるのをやめて、写しを消す
        if (body.data === null) {
          must(await db.from("connector_snapshots").delete().eq("connector_id", connector.id));
        } else if (typeof body.data === "object" && !Array.isArray(body.data)) {
          must(await db.from("connector_snapshots").upsert({ connector_id: connector.id, data: body.data, updated_at: new Date().toISOString() }));
        } else {
          return reply({ error: "bad_request" }, 400);
        }
        return reply({ ok: true });
      }
      case "rotate": {
        const token = newSecret();
        must(await db.from("connectors").update({ url_token_hash: await hash(token) }).eq("id", connector.id));
        return reply({ url: urlFor(token) });
      }
      case "delete":
        must(await db.from("connectors").delete().eq("id", connector.id));
        return reply({ ok: true });
      default:
        return reply({ error: "bad_request" }, 400);
    }
  } catch (error) {
    console.error("connector failed:", error instanceof Error ? error.message : JSON.stringify(error));
    return reply({ error: "temporary" }, 500);
  }
});

// AI（Claude・ChatGPTなど）がつなぐ受付。住所は /functions/v1/mcp/<その人だけの文字>
import { createMcpHandler, McpServer } from "@modelcontextprotocol/server";
import * as z from "zod/v4";
import { type Connector, db, findConnector } from "../_shared/db.ts";
import { checkPlans, localText, weekday } from "../_shared/plans.ts";

const MAX_WAITING = 20;

function clock(minutes: number): string {
  return `${String(Math.floor(minutes / 60)).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}`;
}

function text(value: string, isError = false) {
  return { content: [{ type: "text" as const, text: value }], isError };
}

async function waitingBatches(connector: Connector) {
  const { data, error } = await db.from("connector_batches").select("id, plans, replaces_days")
    .eq("connector_id", connector.id).order("created_at");
  if (error) throw error;
  return data;
}

function makeServer(connector: Connector): McpServer {
  const zone = connector.time_zone;
  const server = new McpServer({ name: "MyStudyApp", title: "MyStudyApp", version: "1.0.0" }, {
    instructions: "MyStudyApp is the user's day planner on their iPhone. Call get_today first to learn the current date, time zone and " +
      "when the user wants their day to end, then make a plan and send it with add_plans. The plans show up when the user opens the app. " +
      "You cannot see plans already in the app, so ask the user about fixed appointments when it matters. Reply in the user's language.",
  });

  server.registerTool("get_today", {
    title: "今日の情報を見る",
    description: "Get the user's current local date and time, time zone, the time they want to finish their day, and plans that were sent " +
      "but not yet picked up by the app. Call this before add_plans.",
    inputSchema: z.object({}),
    annotations: { readOnlyHint: true, openWorldHint: false },
  }, async () => {
    const now = new Date();
    const waiting = await waitingBatches(connector);
    return text(JSON.stringify({
      now: localText(now, zone),
      weekday: weekday(now, zone),
      time_zone: zone,
      wants_to_finish_by: clock(connector.goal_minutes),
      not_yet_picked_up: waiting.map((batch) => ({
        batch_id: batch.id,
        plans: batch.plans.map((plan: { title: string; start: string; end: string }) => ({
          title: plan.title, start: localText(new Date(plan.start), zone), end: localText(new Date(plan.end), zone),
        })),
      })),
    }));
  });

  server.registerTool("add_plans", {
    title: "予定を入れる",
    description: "Send plans (time blocks) to the user's MyStudyApp. Send a whole day in one call. Write times in the user's local time.",
    inputSchema: z.object({
      plans: z.array(z.object({
        title: z.string().max(80).describe("Short name of the plan, in the user's language"),
        start: z.string().max(40).describe("Local start time, e.g. 2026-12-26T14:00"),
        end: z.string().max(40).describe("Local end time, e.g. 2026-12-26T15:30"),
      })).min(1).max(30),
      replace_days: z.boolean().optional().describe(
        "Set true when re-planning: on the days these plans start, upcoming plans sent by an AI earlier that the user has not started or " +
          "edited are replaced. Plans whose time has passed, and plans from the user or their calendar, stay, so send only what is left of " +
          "the day. Default false.",
      ),
    }),
    annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: false },
  }, async ({ plans, replace_days }) => {
    const checked = checkPlans(plans, zone, new Date());
    if ("problems" in checked) return text(`Nothing was saved. Fix these and send all plans again:\n${checked.problems.join("\n")}`, true);
    if ((await waitingBatches(connector)).length >= MAX_WAITING) {
      return text("Nothing was saved. Too many plans are waiting. Ask the user to open MyStudyApp once, then try again.", true);
    }
    const { data, error } = await db.from("connector_batches")
      .insert({ connector_id: connector.id, plans: checked.plans, replaces_days: replace_days ?? false }).select("id").single();
    if (error) throw error;
    const lines = checked.plans.map((plan) =>
      `${localText(new Date(plan.start), zone).replace("T", " ")}–${localText(new Date(plan.end), zone).slice(11)} ${plan.title}`
    );
    return text(`Sent ${lines.length} plan(s). They appear when the user opens MyStudyApp. batch_id: ${data.id}\n${lines.join("\n")}`);
  });

  server.registerTool("cancel_plans", {
    title: "送った予定を取り消す",
    description: "Cancel plans sent with add_plans, only while the app has not picked them up yet.",
    inputSchema: z.object({ batch_id: z.uuid() }),
    annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false },
  }, async ({ batch_id }) => {
    const { data, error } = await db.from("connector_batches").delete().eq("connector_id", connector.id).eq("id", batch_id).select("id");
    if (error) throw error;
    return data.length
      ? text("Canceled.")
      : text("Nothing to cancel. The app already picked these plans up, so the user has to remove them in the app.", true);
  });

  return server;
}

Deno.serve(async (request) => {
  try {
    const token = new URL(request.url).pathname.split("/").filter(Boolean).at(-1) ?? "";
    const connector = await findConnector("url_token_hash", token);
    if (!connector) return Response.json({ error: "Unknown connector URL" }, { status: 404 });
    return await createMcpHandler(() => makeServer(connector), { maxRequestBodySize: 100_000 }).fetch(request);
  } catch (error) {
    // 住所には秘密の文字が入っているので、記録には理由だけを残す
    console.error("mcp failed:", error instanceof Error ? error.message : JSON.stringify(error));
    return Response.json({ error: "Temporary problem" }, { status: 500 });
  }
});

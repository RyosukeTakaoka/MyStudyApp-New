import { createClient } from "@supabase/supabase-js";

export const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false, autoRefreshToken: false },
});

export type Connector = { id: string; time_zone: string; goal_minutes: number };

export function newSecret(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(24));
  return btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_");
}

export async function hash(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/** 秘密の文字に合う受付を探す。無ければ null、データベースの調子が悪ければ例外。 */
export async function findConnector(column: "url_token_hash" | "device_key_hash", secret: string): Promise<Connector | null> {
  if (!/^[A-Za-z0-9_-]{32}$/.test(secret)) return null;
  const { data, error } = await db.from("connectors").select("id, time_zone, goal_minutes").eq(column, await hash(secret)).maybeSingle();
  if (error) throw error;
  return data;
}

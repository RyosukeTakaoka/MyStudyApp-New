// 時刻の計算と、AIから届いた予定の確認。通信は使わないので、そのままテストできる。

/** 時刻のある予定は start と end、時刻を決めない「やること」は date と、なくてもよい minutes。 */
export type RawPlan = { title: string; start?: string; end?: string; date?: string; minutes?: number };
export type Plan = { title: string; start: string; end: string; timeless?: true };

const LOCAL = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?$/;
const HOUR = 3_600_000;

export function isTimeZone(name: unknown): name is string {
  if (typeof name !== "string" || name.length > 64) return false;
  try {
    new Intl.DateTimeFormat("en", { timeZone: name });
    return true;
  } catch {
    return false;
  }
}

function partsIn(zone: string, date: Date): Record<string, string> {
  const format = new Intl.DateTimeFormat("en-CA", {
    timeZone: zone, hourCycle: "h23", weekday: "short",
    year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", second: "2-digit",
  });
  return Object.fromEntries(format.formatToParts(date).map((part) => [part.type, part.value]));
}

/** その場所の時計での表し方（2026-12-26T14:05） */
export function localText(date: Date, zone: string): string {
  const p = partsIn(zone, date);
  return `${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}`;
}

export function weekday(date: Date, zone: string): string {
  return partsIn(zone, date).weekday;
}

function offsetAt(date: Date, zone: string): number {
  const p = partsIn(zone, date);
  const wall = Date.UTC(+p.year, +p.month - 1, +p.day, +p.hour, +p.minute, +p.second);
  return wall - Math.floor(date.getTime() / 1000) * 1000;
}

/** 「+09:00」などが付いていればそのまま、無ければその人の場所の時刻として読む。読めなければ null。 */
export function readTime(text: string, zone: string): Date | null {
  const match = LOCAL.exec(text);
  if (!match) {
    if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}.*(Z|[+-]\d{2}:?\d{2})$/.test(text)) return null;
    const date = new Date(text);
    return Number.isNaN(date.getTime()) ? null : date;
  }
  const [, y, mo, d, h, mi, s] = match;
  const wall = Date.UTC(+y, +mo - 1, +d, +h, +mi, +(s ?? 0));
  // 2月30日や25時のような、ない時刻を直して受け取らない
  if (new Date(wall).toISOString().slice(0, 16) !== `${y}-${mo}-${d}T${h}:${mi}`) return null;
  // 夏時間の切りかわりでもずれないように、1回求め直す
  const guess = new Date(wall - offsetAt(new Date(wall), zone));
  return new Date(wall - offsetAt(guess, zone));
}

export function isDay(text: string): boolean {
  return /^\d{4}-\d{2}-\d{2}$/.test(text) && readTime(`${text}T00:00`, "UTC") !== null;
}

/** 予定1つを、AIに見せる1行にする */
export function describe(plan: Plan, zone: string): string {
  const start = localText(new Date(plan.start), zone);
  if (!plan.timeless) return `${start.replace("T", " ")}–${localText(new Date(plan.end), zone).slice(11)} ${plan.title}`;
  const minutes = Math.round((Date.parse(plan.end) - Date.parse(plan.start)) / 60_000);
  return `${start.slice(0, 10)} (no time${minutes ? `, about ${minutes} min` : ""}) ${plan.title}`;
}

/** すべて正しい時だけ予定を返す。1つでもおかしければ、AIが直せるように理由を返す。 */
export function checkPlans(raw: RawPlan[], zone: string, now: Date): { plans: Plan[] } | { problems: string[] } {
  const problems: string[] = [];
  const today = localText(now, zone).slice(0, 10);
  const plans = raw.map((item, index): Plan => {
    const title = item.title.trim();
    const name = `${index + 1}: ${title || "(no title)"}`;
    if (!title) problems.push(`${name} — title is empty`);
    if (item.date !== undefined) {
      const start = isDay(item.date) ? readTime(`${item.date}T00:00`, zone) : null;
      if (item.start !== undefined || item.end !== undefined) problems.push(`${name} — use either date (no time) or start and end, not both`);
      else if (!start) problems.push(`${name} — date must look like 2026-12-26`);
      else if (item.date < today || start.getTime() > now.getTime() + 90 * 24 * HOUR) {
        problems.push(`${name} — date must be between today and 90 days from now. Today is ${today}`);
      }
      const from = start?.getTime() ?? 0;
      return { title, start: new Date(from).toISOString(), end: new Date(from + (item.minutes ?? 0) * 60_000).toISOString(), timeless: true };
    }
    if (item.minutes !== undefined) problems.push(`${name} — minutes is only for tasks with date and no time`);
    const start = readTime(item.start ?? "", zone);
    const end = readTime(item.end ?? "", zone);
    if (!start || !end) {
      problems.push(`${name} — start and end must look like 2026-12-26T14:00. For a task without a time, send date instead`);
    } else if (end <= start) {
      problems.push(`${name} — end must be after start (use the next date if it passes midnight)`);
    } else if (end.getTime() - start.getTime() > 24 * HOUR) {
      problems.push(`${name} — a plan can be at most 24 hours`);
    } else if (start.getTime() < now.getTime() - 24 * HOUR || start.getTime() > now.getTime() + 90 * 24 * HOUR) {
      problems.push(`${name} — start must be between yesterday and 90 days from now. Now is ${localText(now, zone)}`);
    }
    return { title, start: start?.toISOString() ?? "", end: end?.toISOString() ?? "" };
  });
  return problems.length ? { problems } : { plans };
}

import { checkPlans, describe, isDay, isTimeZone, localText, readTime } from "./plans.ts";

function same(actual: unknown, expected: unknown) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) throw new Error(`${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
}
const now = new Date("2026-12-26T05:00:00Z"); // 日本の14:00

Deno.test("時刻は、その人の場所の時計で読む", () => {
  same(readTime("2026-12-26T14:00", "Asia/Tokyo")?.toISOString(), "2026-12-26T05:00:00.000Z");
  same(readTime("2026-12-26T14:00:30", "Asia/Tokyo")?.toISOString(), "2026-12-26T05:00:30.000Z");
  same(readTime("2026-12-26T14:00:00+01:00", "Asia/Tokyo")?.toISOString(), "2026-12-26T13:00:00.000Z");
  same(readTime("2026-07-01T09:00", "America/New_York")?.toISOString(), "2026-07-01T13:00:00.000Z");
  same(readTime("2026-03-08T12:00", "America/New_York")?.toISOString(), "2026-03-08T16:00:00.000Z");
  same(localText(now, "Asia/Tokyo"), "2026-12-26T14:00");
});

Deno.test("ない時刻や、読めない文字は受け取らない", () => {
  for (const text of ["2026-02-30T10:00", "2026-12-26T25:00", "2026-12-26", "14:00", "明日", ""]) same(readTime(text, "Asia/Tokyo"), null);
  same(isTimeZone("Asia/Tokyo"), true);
  same(isTimeZone("Tokyo!"), false);
});

Deno.test("1つでもおかしければ、何も受け取らずに理由を返す", () => {
  const good = { title: " 勉強 ", start: "2026-12-26T23:30", end: "2026-12-27T00:30" };
  same(checkPlans([good], "Asia/Tokyo", now), { plans: [{ title: "勉強", start: "2026-12-26T14:30:00.000Z", end: "2026-12-26T15:30:00.000Z" }] });
  const bad = checkPlans([good, { title: "逆", start: "2026-12-26T23:30", end: "2026-12-26T00:30" }, { title: "古い", start: "2025-12-26T09:00", end: "2025-12-26T10:00" }], "Asia/Tokyo", now);
  if (!("problems" in bad) || bad.problems.length !== 2) throw new Error(JSON.stringify(bad));
});

Deno.test("時刻なしのやることは、その日の0時から、めやすの長さで受け取る", () => {
  const ok = checkPlans([{ title: "電話", date: "2026-12-26" }, { title: "本", date: "2026-12-27", minutes: 30 }], "Asia/Tokyo", now);
  same(ok, { plans: [
    { title: "電話", start: "2026-12-25T15:00:00.000Z", end: "2026-12-25T15:00:00.000Z", timeless: true },
    { title: "本", start: "2026-12-26T15:00:00.000Z", end: "2026-12-26T15:30:00.000Z", timeless: true },
  ] });
  if ("plans" in ok) same(ok.plans.map((plan) => describe(plan, "Asia/Tokyo")), ["2026-12-26 (no time) 電話", "2026-12-27 (no time, about 30 min) 本"]);
  const bad = checkPlans([
    { title: "きのう", date: "2026-12-25" }, { title: "両方", date: "2026-12-26", start: "2026-12-26T10:00" },
    { title: "ない日", date: "2026-02-30" }, { title: "何もない" }, { title: "分だけ", start: "2026-12-26T15:00", end: "2026-12-26T16:00", minutes: 5 },
  ], "Asia/Tokyo", now);
  if (!("problems" in bad) || bad.problems.length !== 5) throw new Error(JSON.stringify(bad));
  same([isDay("2026-12-26"), isDay("2026-13-01"), isDay("26")], [true, false, false]);
});

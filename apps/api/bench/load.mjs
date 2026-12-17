// What the api adds to a dictation, and how many it holds at once: real api, real Postgres, fake ElevenLabs and Claude.
// Nothing leaves this machine, nothing is billed. README.md says how to run it, on the Mac and on the VPS.
//   bun apps/api/bench/load.mjs <url of an EMPTY database> [dictations per second, separated by commas]
//       [--old <binary or image>] [--new <binary or image>] [--seconds 20] [--throwaway]
// A dictation is what the app sends: a transcription token, then the text to put in form, then the seconds used. They start at
// a steady pace whatever the api answers, as people do. Three ways take turns in the same run: the old one, the old one again,
// whose difference is the noise of the machine, and the new one. Each has its own api, so its own processor time.
import { $, SQL } from "bun";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { parseArgs } from "node:util";
import { migrate, start } from "./api.mjs";

const { values: given, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    old: { type: "string" },
    new: { type: "string" },
    seconds: { type: "string", default: "20" },
    throwaway: { type: "boolean", default: false },
  },
});
const [database, paces = "5,20,50,100"] = positionals;
if (!database) throw new Error("usage: bun apps/api/bench/load.mjs <url of an empty database> [5,20,50,100], see README.md");
const { hostname, search } = new URL(database);
// `?host=` would lead elsewhere than the name before it.
if (!given.throwaway && (!["localhost", "127.0.0.1"].includes(hostname) || search)) {
  throw new Error("this database is not on this machine: --throwaway says that it is empty and made to be thrown away");
}
const [FIRST_PORT, PEOPLE, SECONDS] = [8971, 3000, Number(given.seconds)];
/** What the providers take, in milliseconds. */
const [TOKEN_MS, TEXT_MS] = [60, 450];

const sql = new SQL(database, { max: 1 });
// Before anything is written, the migrations included: whatever the database holds is somebody's.
const [{ count }] = await sql`
  SELECT count(*)::int AS count FROM pg_tables WHERE schemaname NOT IN ('pg_catalog', 'information_schema')`;
if (count > 0) throw new Error(`this database is not empty: it has ${count} tables`);

async function built() {
  const root = new URL("..", import.meta.url).pathname;
  await $`cargo build --release --quiet`.cwd(root).env({ ...process.env, SQLX_OFFLINE: "true" });
  return `${process.env.CARGO_TARGET_DIR ?? `${root}target`}/release/souffle-api`;
}
const fresh = given.new ?? (await built());
const old = { api: given.old ?? fresh, token: {} };
const ways = [
  { name: "old", ...old },
  { name: "old again", ...old },
  { name: "new", api: fresh, token: { language: "fr", removes_fillers: false } },
];

const fake = Bun.serve({
  port: 0,
  hostname: "127.0.0.1",
  async fetch(request) {
    await request.text();
    if (new URL(request.url).pathname.includes("single-use-token")) {
      await Bun.sleep(TOKEN_MS);
      return Response.json({ token: "sutkn_fake" });
    }
    await Bun.sleep(TEXT_MS);
    const content = [{ type: "text", text: "Bonjour Sophie, on se voit jeudi matin ?" }];
    const usage = { input_tokens: 900, output_tokens: 40 };
    return Response.json({ id: "msg_fake", type: "message", role: "assistant", model: "claude-haiku-5-5", content, stop_reason: "end_turn", usage });
  },
});
const settings = {
  DATABASE_URL: database,
  SOUFFLE_MAILER: "console",
  SOUFFLE_TRIAL_HISTORY_KEY: randomBytes(32).toString("hex"),
  SOUFFLE_TESTERS_DAILY_BUDGET_DOLLARS: "100000",
  ELEVENLABS_BASE_URL: `http://127.0.0.1:${fake.port}`,
  ANTHROPIC_BASE_URL: `http://127.0.0.1:${fake.port}`,
  ELEVENLABS_API_KEY: "fake",
  ANTHROPIC_API_KEY: "fake",
};

const sessions = Array.from({ length: PEOPLE }, () => randomBytes(32).toString("hex"));
async function signEverybodyIn() {
  const people = sessions.map((token, n) => ({ id: randomUUID(), email: `p${n}@exemple.fr`, hash: createHash("sha256").update(token).digest("hex") }));
  for (let i = 0; i < people.length; i += 500) {
    const some = JSON.stringify(people.slice(i, i + 500));
    await sql`INSERT INTO accounts (id, email, mailbox, trial_ends_at, free_until)
      SELECT (p->>'id')::uuid, p->>'email', p->>'email', now(), now() + interval '1 day' FROM jsonb_array_elements(${some}::text::jsonb) p`;
    await sql`INSERT INTO sessions (account_id, token_hash, device_name, app_version)
      SELECT (p->>'id')::uuid, decode(p->>'hash', 'hex'), 'bench', '9.0.0' FROM jsonb_array_elements(${some}::text::jsonb) p`;
  }
}

const prompt = "Mets ce texte en forme. ".repeat(120);
let turn = 0;

/** One dictation by `way`, by the next person; what each step took beyond its provider goes to `way.seen`. */
async function dictate(way) {
  const session = sessions[turn++ % PEOPLE];
  const { seen } = way;
  const headers = { authorization: `Bearer ${session}`, "x-souffle-version": "9.0.0", "content-type": "application/json" };
  const timed = async (kind, provider, path, body) => {
    const begun = performance.now();
    const answer = await fetch(way.running.url + path, { method: "POST", headers, body: JSON.stringify(body) });
    const said = await answer.text();
    seen[kind].push(performance.now() - begun - provider);
    if (answer.ok) return;
    const refusal = `${answer.status} ${said.slice(0, 60)}`;
    seen.refused[refusal] = (seen.refused[refusal] ?? 0) + 1;
  };
  const id = randomUUID();
  await timed("token", TOKEN_MS, "/v1/transcription/token", { purpose: "dictation", token_id: id, ...way.token });
  const messages = [{ role: "user", content: "euh bonjour sophie on se voit mardi non jeudi matin" }];
  await timed("text", TEXT_MS, "/v1/messages", { model: "claude-haiku-5-5", max_tokens: 400, system: prompt, messages });
  await timed("report", 0, "/v1/transcription/usage", { token_id: id, seconds: 8 });
}

/** `count` dictations, the ways in turn, `pace` a second in all. */
async function run(count, pace) {
  for (const way of ways) {
    way.seen = { token: [], text: [], report: [], refused: {} };
    way.cpuBefore = await way.running.cpuSeconds();
  }
  const [started, under] = [performance.now(), []];
  for (let n = 0; n < count; n++) {
    const due = started + (n * 1000) / pace;
    if (due > performance.now()) await Bun.sleep(due - performance.now());
    under.push(dictate(ways[n % ways.length]));
  }
  await Promise.all(under);
}

const at = (values, share) => values.toSorted((a, b) => a - b)[Math.floor((values.length - 1) * share)] ?? 0;
const KINDS = ["token", "text", "report"];

async function say(pace) {
  for (const { name, running, cpuBefore, seen } of ways) {
    const each = (((await running.cpuSeconds()) - cpuBefore) * 1000) / seen.token.length;
    const times = KINDS.map((kind) => `${at(seen[kind], 0.5).toFixed(1)}/${at(seen[kind], 0.95).toFixed(1)} ms`);
    console.log([pace, name, seen.token.length, ...times, `${each.toFixed(1)} ms`, JSON.stringify(seen.refused)].join(" | "));
  }
  const [first, ...others] = ways;
  for (const { name, seen } of others) {
    const more = KINDS.map((kind) => (at(seen[kind], 0.5) - at(first.seen[kind], 0.5)).toFixed(1));
    console.log(`${pace} | ${name} − old, medians: token ${more[0]} ms, text ${more[1]} ms, report ${more[2]} ms`);
  }
}

try {
  await migrate(fresh, settings);
  await signEverybodyIn();
  for (const [n, way] of ways.entries()) way.running = await start(way.api, FIRST_PORT + n, settings);
  // The first calls of a server open its connections: not what is measured.
  await run(30, 10);
  console.log("dictations/s in all | way | dictations | added to the token p50/p95 | to the text | report | cpu per dictation | refused");
  for (const pace of paces.split(",").map(Number)) {
    await run(pace * SECONDS, pace);
    await say(pace);
  }
} finally {
  await Promise.all(ways.map((way) => way.running?.stop()));
  fake.stop(true);
  await sql.end();
}

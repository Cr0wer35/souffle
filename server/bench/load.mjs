// How many dictations at once the api holds: real api, real Postgres, fake ElevenLabs and Claude. Nothing leaves this Mac.
//   bun server/bench/load.mjs <url of an EMPTY local database> [dictations per second, separated by commas]
// A dictation is what the app sends: a transcription token, then the text to put in form, then the seconds used. They start at
// a steady pace whatever the api answers, as people do. Says, for each pace, what the api adds to the providers' time, and the
// processor time of one dictation, which is what carries over to another machine.
import { $ } from "bun";
import { createHash, randomBytes, randomUUID } from "node:crypto";

const [database, paces = "5,20,50,100"] = process.argv.slice(2);
if (!database || !/@(localhost|127\.0\.0\.1)[:/]/.test(database)) {
  throw new Error("usage: bun server/bench/load.mjs <url of an empty local database> [5,20,50,100]");
}
const ROOT = new URL("..", import.meta.url).pathname;
const [API, FAKE, SECONDS, PEOPLE] = [8971, 8972, 20, 3000];
/** What the providers take, in milliseconds. */
const [TOKEN_MS, TEXT_MS] = [60, 450];

const fake = Bun.serve({
  port: FAKE,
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

await $`cargo build --release --quiet`.cwd(ROOT).env({ ...process.env, SQLX_OFFLINE: "true" });
const binary = `${process.env.CARGO_TARGET_DIR ?? `${ROOT}target`}/release/souffle-api`;
const env = {
  ...process.env,
  DATABASE_URL: database,
  SOUFFLE_BIND: `127.0.0.1:${API}`,
  SOUFFLE_MAILER: "console",
  SOUFFLE_TRIAL_HISTORY_KEY: randomBytes(32).toString("hex"),
  SOUFFLE_TESTERS_DAILY_BUDGET_DOLLARS: "100000",
  ELEVENLABS_BASE_URL: `http://127.0.0.1:${FAKE}`,
  ANTHROPIC_BASE_URL: `http://127.0.0.1:${FAKE}`,
  ELEVENLABS_API_KEY: "fake",
  ANTHROPIC_API_KEY: "fake",
};
await $`${binary} migrate`.env(env).quiet();

const sessions = Array.from({ length: PEOPLE }, () => randomBytes(32).toString("hex"));
const sql = new Bun.SQL(database, { max: 1 });
const [{ count }] = await sql`SELECT count(*)::int AS count FROM accounts`;
if (count > 0) throw new Error("this database is not empty");
const people = sessions.map((token, n) => ({ id: randomUUID(), email: `p${n}@exemple.fr`, hash: createHash("sha256").update(token).digest("hex") }));
for (let i = 0; i < people.length; i += 500) {
  const some = JSON.stringify(people.slice(i, i + 500));
  await sql`INSERT INTO accounts (id, email, mailbox, trial_ends_at, free_until)
    SELECT (p->>'id')::uuid, p->>'email', p->>'email', now(), now() + interval '1 day' FROM jsonb_array_elements(${some}::text::jsonb) p`;
  await sql`INSERT INTO sessions (account_id, token_hash, device_name, app_version)
    SELECT (p->>'id')::uuid, decode(p->>'hash', 'hex'), 'bench', '9.0.0' FROM jsonb_array_elements(${some}::text::jsonb) p`;
}

const api = Bun.spawn([binary], { env, stdout: "ignore", stderr: "ignore" });
const ask = (path, session, body) =>
  fetch(`http://127.0.0.1:${API}${path}`, {
    method: "POST",
    headers: { authorization: `Bearer ${session}`, "x-souffle-version": "9.0.0", "content-type": "application/json" },
    body: JSON.stringify(body),
  });
const cpuSeconds = async () => {
  const [minutes, seconds] = (await $`ps -o time= -p ${api.pid}`.text()).trim().split(":");
  return Number(minutes) * 60 + Number(seconds);
};
const prompt = "Mets ce texte en forme. ".repeat(120);

async function dictate(session, seen) {
  const id = randomUUID();
  const timed = async (kind, provider, path, body) => {
    const start = performance.now();
    const answer = await ask(path, session, body);
    const said = await answer.text();
    seen[kind].push(performance.now() - start - provider);
    if (!answer.ok) seen.refused[`${answer.status} ${said.slice(0, 60)}`] = (seen.refused[`${answer.status} ${said.slice(0, 60)}`] ?? 0) + 1;
  };
  await timed("token", TOKEN_MS, "/v1/transcription/token", { purpose: "dictation", token_id: id });
  const messages = [{ role: "user", content: "euh bonjour sophie on se voit mardi non jeudi matin" }];
  await timed("text", TEXT_MS, "/v1/messages", { model: "claude-haiku-5-5", max_tokens: 400, system: prompt, messages });
  await timed("report", 0, "/v1/transcription/usage", { token_id: id, seconds: 8 });
}

const at = (values, share) => Math.round(values.sort((a, b) => a - b)[Math.floor((values.length - 1) * share)] ?? 0);
try {
  for (let tries = 0; !(await fetch(`http://127.0.0.1:${API}/health`).then((a) => a.ok, () => false)); tries++) {
    if (tries > 50) throw new Error("the api did not start");
    await Bun.sleep(100);
  }
  console.log("dictations/s | added to the token p50/p95 | to the text p50/p95 | report p50/p95 | cpu per dictation | refused");
  let next = 0;
  for (const pace of paces.split(",").map(Number)) {
    const seen = { token: [], text: [], report: [], refused: {} };
    const [before, started, running] = [await cpuSeconds(), performance.now(), []];
    for (let n = 0; n < pace * SECONDS; n++) {
      const due = started + (n * 1000) / pace;
      if (due > performance.now()) await Bun.sleep(due - performance.now());
      running.push(dictate(sessions[next++ % PEOPLE], seen));
    }
    await Promise.all(running);
    const each = ((await cpuSeconds()) - before) / running.length;
    const of = (values) => `${at(values, 0.5)}/${at(values, 0.95)} ms`;
    console.log(`${pace} | ${of(seen.token)} | ${of(seen.text)} | ${of(seen.report)} | ${(each * 1000).toFixed(1)} ms | ${JSON.stringify(seen.refused)}`);
  }
} finally {
  api.kill();
  fake.stop(true);
  await sql.end();
}

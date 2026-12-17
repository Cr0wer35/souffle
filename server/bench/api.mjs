// One souffle-api under load, on this machine: a binary, or an image Docker already has. It gets the settings of the bench
// and nothing else of the environment, where a real key could be.
import { $ } from "bun";
import { existsSync } from "node:fs";

/** What `api` runs: a file is a binary, any other name an image. An image shares the machine's network: Linux only. */
function command(api, name, settings, ...args) {
  if (existsSync(api)) return { cmd: [api, ...args], env: settings };
  // By name: the values, the address of the database among them, stay out of the list of processes.
  const named = Object.keys(settings).flatMap((key) => ["-e", key]);
  const docker = ["docker", "run", "--rm", "--pull", "never", "--network", "host", "--name", name];
  return { cmd: [...docker, ...named, api, ...args], env: { ...process.env, ...settings } };
}

export async function migrate(api, settings) {
  // An image from before `migrate` would serve instead: not to the whole world, and not for ever.
  const { cmd, env } = command(api, "souffle-load-migrate", { ...settings, SOUFFLE_BIND: "127.0.0.1:0" }, "migrate");
  const run = Bun.spawn(cmd, { env, stdout: "ignore", stderr: "inherit", timeout: 60_000 });
  if ((await run.exited) !== 0) throw new Error(`${api}: the migrations failed`);
}

export async function start(api, port, settings) {
  const name = `souffle-load-${port}`;
  const { cmd, env } = command(api, name, { ...settings, SOUFFLE_BIND: `127.0.0.1:${port}` });
  const run = Bun.spawn(cmd, { env, stdout: "ignore", stderr: "ignore" });
  const stop = async () => {
    run.kill();
    await run.exited;
  };
  const url = `http://127.0.0.1:${port}`;
  for (let tries = 0; !(await fetch(`${url}/health`).then((a) => a.ok, () => false)); tries++) {
    if (tries > 50 || run.exitCode !== null) {
      await stop();
      throw new Error(`${api} did not start on port ${port}`);
    }
    await Bun.sleep(100);
  }
  return { url, stop, cpuSeconds: () => (existsSync(api) ? cpuOfProcess(run.pid) : cpuOfContainer(name)) };
}

async function cpuOfProcess(pid) {
  if (process.platform === "linux") return ofStat(await Bun.file(`/proc/${pid}/stat`).text());
  return ofClock(await $`ps -o time= -p ${pid}`.text());
}

async function cpuOfContainer(name) {
  return ofStat(await $`docker exec ${name} cat /proc/1/stat`.text());
}

/** `[[DD-]HH:]MM:SS[.cc]`, as `ps` says it. */
function ofClock(text) {
  const [clock, days = "0"] = text.trim().split("-").reverse();
  return Number(days) * 86_400 + clock.split(":").reduce((sum, part) => sum * 60 + Number(part), 0);
}

/** Linux: in hundredths of a second, where its `ps` only says whole seconds, as much as a thousand dictations take. */
function ofStat(text) {
  const [user, system] = text.slice(text.lastIndexOf(")") + 2).split(" ").slice(11, 13);
  return (Number(user) + Number(system)) / 100;
}

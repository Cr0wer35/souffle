// A headless Chrome driven by its own protocol: no package to install.
import { spawn } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

const CHROME = process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

export async function openChrome() {
  const profile = await mkdtemp(join(tmpdir(), "souffle-compare-"));
  const flags = ["--headless=new", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files", "--remote-debugging-port=0"];
  const chrome = spawn(CHROME, [...flags, `--user-data-dir=${profile}`, "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
  // Never left behind: macOS takes an invisible Chrome for the person's own, which then no longer opens (2026-12-17).
  process.once("exit", () => chrome.kill("SIGKILL"));
  for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) process.once(signal, () => process.exit(1));
  const socket = new WebSocket(await address(chrome));
  await new Promise((resolve, reject) => Object.assign(socket, { onopen: resolve, onerror: reject }));
  const call = caller(socket);
  return {
    open: (url, width, options) => openPage(call, url, width, options),
    async close() {
      const gone = new Promise((resolve) => chrome.once("exit", resolve));
      chrome.kill();
      await gone;
      await rm(profile, { recursive: true, force: true, maxRetries: 5 });
    },
  };
}

function address(chrome) {
  return new Promise((resolve, reject) => {
    let said = "";
    chrome.stderr.on("data", (data) => {
      said += data;
      const found = said.match(/ws:\/\/\S+/);
      if (found) resolve(found[0]);
    });
    chrome.once("error", reject);
    chrome.once("exit", () => reject(new Error(`Chrome stopped: ${said}`)));
  });
}

/** Sends a command, waits for its answer; `once` waits for an event of one page. */
function caller(socket) {
  const waiting = new Map();
  let last = 0;
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    const key = message.id ?? `${message.sessionId} ${message.method}`;
    waiting.get(key)?.(message);
    waiting.delete(key);
  };
  const call = async (method, params = {}, sessionId = undefined) => {
    const id = ++last;
    const answer = new Promise((resolve) => waiting.set(id, resolve));
    socket.send(JSON.stringify({ id, method, params, sessionId }));
    const { error, result } = await answer;
    if (error) throw new Error(`${method}: ${error.message}`);
    return result;
  };
  call.once = (method, sessionId) => new Promise((resolve) => waiting.set(`${sessionId} ${method}`, resolve));
  return call;
}

async function openPage(call, url, width, { reducedMotion = false, scale = 1 } = {}) {
  const { targetId } = await call("Target.createTarget", { url: "about:blank" });
  const { sessionId } = await call("Target.attachToTarget", { targetId, flatten: true });
  const send = (method, params) => call(method, params, sessionId);
  await send("Page.enable");
  await send("Emulation.setDeviceMetricsOverride", { width, height: 900, deviceScaleFactor: scale, mobile: false });
  const features = [{ name: "prefers-reduced-motion", value: reducedMotion ? "reduce" : "no-preference" }];
  await send("Emulation.setEmulatedMedia", { features });
  const loaded = call.once("Page.loadEventFired", sessionId);
  await send("Page.navigate", { url });
  await loaded;

  const run = async (code, ...args) => {
    const expression = `(${code})(...${JSON.stringify(args)})`;
    const { result, exceptionDetails } = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  };
  await run(async () => {
    document.querySelectorAll("img").forEach((image) => (image.loading = "eager"));
    await document.fonts.ready;
    await Promise.all([...document.images].map((image) => image.decode().catch(() => {})));
  });
  return {
    run,
    // Une fenêtre aussi haute que la page : ce qui tient à l'écran (une barre latérale fixe) court alors jusqu'en bas.
    stretch: (height) => send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: scale, mobile: false }),
    async picture(height) {
      const clip = { x: 0, y: 0, width, height, scale: 1 };
      const { data } = await send("Page.captureScreenshot", { format: "png", captureBeyondViewport: true, clip });
      return Buffer.from(data, "base64");
    },
    close: () => call("Target.closeTarget", { targetId }),
  };
}

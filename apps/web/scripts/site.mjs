// The built site, served on this Mac for as long as a script needs it.
import { createServer } from "node:net";
import { fileURLToPath } from "node:url";
import { preview } from "astro";

const ROOT = fileURLToPath(new URL("../", import.meta.url));

async function freePort() {
  const server = createServer();
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const { port } = server.address();
  await new Promise((resolve) => server.close(resolve));
  return port;
}

export async function serveSite() {
  const port = await freePort();
  const server = await preview({ root: ROOT, server: { port, host: "127.0.0.1" }, logLevel: "error" });
  return { address: `http://127.0.0.1:${port}`, stop: () => server.stop() };
}

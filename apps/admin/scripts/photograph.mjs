// Pictures of the back office for the design canvas, over the invented people of demo.sql.
//   1. an empty local database filled with demo.sql, the API in front of it, its output in a file, and `make admin` (AGENTS.md)
//   2. bun scripts/photograph.mjs claire@exemple.fr <file with the API's output, where the sign-in code is printed>
// Writes packages/design/canvas/office/*.png, 2 pixels per point, like the pictures of the Mac app.
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { setTimeout as wait } from "node:timers/promises";
import { openChrome } from "../../web/scripts/chrome.mjs";

const [email, output] = process.argv.slice(2);
if (!email || !output) throw new Error("usage: bun scripts/photograph.mjs <admin address> <file with the API's output>");

const OFFICE = process.env.OFFICE ?? "http://localhost:4322";
const OUT = new URL("../../../packages/design/canvas/office/", import.meta.url);
const PAGES = { "aujourd-hui": "/", retours: "/retours", personnes: "/personnes", performance: "/performance" };
const [COMPUTER, PHONE] = [1280, 390];

const height = () => document.documentElement.scrollHeight;
// Les champs sont tenus par React : la valeur passe par le setter natif et un évènement `input`, puis le formulaire part.
const send = (field, value) => {
  const input = document.querySelector(field);
  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(input, value);
  input.dispatchEvent(new Event("input", { bubbles: true }));
  setTimeout(() => input.form.requestSubmit(), 100);
};
const isReady = () => document.querySelector("[data-screen]")?.dataset.screen === "ready";

async function until(page, condition, what) {
  for (let tries = 0; tries < 50; tries++) {
    if (await page.run(condition)) return;
    await wait(100);
  }
  throw new Error(`${what} never came`);
}

const chrome = await openChrome();
const open = (path, width) => chrome.open(OFFICE + path, width, { scale: 2, reducedMotion: true });
const keep = async (page, name) => {
  const tall = await page.run(height);
  await page.stretch(tall);
  await wait(300);
  await writeFile(new URL(`office-${name}.png`, OUT), await page.picture(await page.run(height)));
};

try {
  await mkdir(OUT, { recursive: true });
  const door = await open("/connexion", COMPUTER);
  // L'écran est une île React : ses champs n'existent qu'une fois elle montée.
  await until(door, () => !!document.querySelector("#email"), "the sign-in form");
  await keep(door, "connexion");
  await door.run(send, "#email", email);
  await wait(1500);
  const code = (await readFile(output, "utf8")).match(/^\s*(\d{6})\s*$/gm).at(-1).trim();
  await until(door, () => !!document.querySelector("#code"), "the code field");
  await door.run(send, "#code", code);
  await until(door, isReady, "the first page");
  await door.close();

  for (const [name, path] of Object.entries(PAGES)) {
    for (const [width, suffix] of [[COMPUTER, ""], [PHONE, "-telephone"]]) {
      const page = await open(path, width);
      await until(page, isReady, path);
      await keep(page, name + suffix);
      await page.close();
    }
  }
} finally {
  await chrome.close();
}

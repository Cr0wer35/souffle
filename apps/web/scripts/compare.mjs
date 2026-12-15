// Run by compare.sh, which says what it does.
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import sharp from "sharp";
import { openChrome } from "./chrome.mjs";
import { serveSite } from "./site.mjs";

const ROOT = new URL("../", import.meta.url);
const BOARDS = process.env.BOARDS ?? fileURLToPath(new URL("../../packages/design/canvas/out/project", ROOT));
const MOMENT = Number(process.env.MOMENT ?? 7000);
const OUT = fileURLToPath(new URL("compare/", ROOT));
const PAGES = {
  accueil: { path: "/", board: "Site-Accueil" },
  dictee: { path: "/dictee", board: "Site-Dictee" },
  correction: { path: "/correction", board: "Site-Correction" },
  reunions: { path: "/reunions", board: "Site-Reunions" },
  tarifs: { path: "/tarifs", board: "Site-Tarifs" },
  blog: { path: "/blog", board: "Site-Blog" },
  article: { path: "/blog/majuscules-accentuees-mac", board: "Site-Article" },
  pourquoi: { path: "/pourquoi-souffle", board: "Site-Pourquoi" },
  telecharger: { path: "/telecharger", board: "Site-Telecharger" },
  confidentialite: { path: "/confidentialite", board: "Site-Confidentialite" },
  conditions: { path: "/conditions", board: "Site-Conditions" },
  mentions: { path: "/mentions-legales", board: "Site-Mentions" },
  envolee: { path: "/404", board: "Site-Envolee" },
};
const SIZES = [{ width: 1440, suffix: "" }, { width: 390, suffix: "-Telephone" }];
/** Phones, tablets, small laptops, the size drawn: between the two drawings, `styles/zoom.css`. */
const ALONE = [360, 390, 600, 768, 1024, 1280, 1366, 1440];
// Two renderings of the same text differ by a hair: a pixel counts from this gap, out of 255, on one channel.
const VISIBLE = 40;

// MARK: - In the page

const pageHeight = () => Math.round([...document.querySelectorAll("footer")].at(-1).getBoundingClientRect().bottom + scrollY);

const freeze = (moment) => {
  // What waits for the scroll is shown, as if it had been reached (components/Scenes.astro).
  document.querySelectorAll("[data-arriving]").forEach((piece) => {
    for (const property of ["opacity", "visibility", "transform", "translate"]) piece.style.removeProperty(property);
  });
  document.getAnimations().forEach((animation) => {
    animation.pause();
    animation.currentTime = moment;
  });
};

const readText = () => document.body.innerText.split("\n").map((line) => line.trim()).filter(Boolean);

/** Half a minute, by steps of 400 ms: the blocks whose height changes. The site is always the same length to scroll. */
const unsteady = () => {
  const animations = document.getAnimations();
  const inFlow = (element) => {
    const { position, display } = getComputedStyle(element);
    return !element.closest("svg") && position !== "absolute" && display !== "inline";
  };
  const blocks = [...document.querySelectorAll("header, section, section *, header *")].filter(inFlow);
  const heights = new Map(blocks.map((block) => [block, new Set()]));
  for (let moment = 0; moment < 30000; moment += 400) {
    animations.forEach((animation) => {
      animation.pause();
      animation.currentTime = moment;
    });
    heights.forEach((seen, block) => seen.add(block.offsetHeight));
  }
  return [...heights].filter(([, seen]) => Math.max(...seen) - Math.min(...seen) > 1)
    .map(([block, seen]) => `${block.tagName.toLowerCase()}.${block.className} ${Math.min(...seen)}-${Math.max(...seen)}`);
};

/** The texts that leave the screen, apart from the ribbons made for it, and whether the page is wider than the screen. */
const leaving = () => {
  const found = [];
  const texts = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  while (texts.nextNode()) {
    const { textContent, parentElement } = texts.currentNode;
    if (!textContent.trim() || parentElement.closest("[data-slides], svg, style") || !parentElement.checkVisibility({ opacityProperty: true })) continue;
    const range = document.createRange();
    range.selectNodeContents(texts.currentNode);
    const { width, left, right } = range.getBoundingClientRect();
    if (width > 0 && (right > innerWidth + 1 || left < -1)) found.push(textContent.trim().slice(0, 40));
  }
  scrollTo(50, 0);
  return scrollX > 0 ? ["the page is wider than the screen", ...found] : found;
};

// MARK: - Outside

/** The board without the script that only works in the canvas. */
async function boardAddress(name, folder) {
  const html = await readFile(join(BOARDS, `${name}.dc.html`), "utf8");
  const file = join(folder, `${name}.html`);
  await writeFile(file, html.replace('<script src="./support.js"></script>', ""));
  return pathToFileURL(file).href;
}

async function shoot(chrome, url, width) {
  const page = await chrome.open(url, width);
  const height = await page.run(pageHeight);
  await page.run(freeze, MOMENT);
  const text = await page.run(readText);
  const picture = await page.picture(height);
  await page.close();
  return { height, text, picture };
}

/** Board, site and differences side by side; the share of pixels that differ, and the heights where they are. */
async function differences(board, site, width, file) {
  const height = Math.max(board.height, site.height);
  const raw = ({ picture }) =>
    sharp(picture).removeAlpha().resize({ width, height, fit: "contain", position: "top", background: "#f0f" }).raw().toBuffer();
  const [a, b] = await Promise.all([raw(board), raw(site)]);
  const marked = Buffer.alloc(a.length, 255);
  const rows = new Set();
  let count = 0;
  for (let i = 0; i < a.length; i += 3) {
    const gap = Math.max(Math.abs(a[i] - b[i]), Math.abs(a[i + 1] - b[i + 1]), Math.abs(a[i + 2] - b[i + 2]));
    if (gap <= VISIBLE) continue;
    marked.set([230, 0, 0], i);
    rows.add(Math.floor(i / 3 / width));
    count++;
  }
  const layer = (input, left) => ({ input, left, top: 0, raw: { width, height, channels: 3 } });
  const sheet = { width: width * 3 + 40, height, channels: 3, background: "#8888a0" };
  await sharp({ create: sheet }).composite([layer(a, 0), layer(b, width + 20), layer(marked, 2 * (width + 20))]).png().toFile(file);
  return { share: (100 * count) / (width * height), bands: bands([...rows]) };
}

function bands(rows) {
  const found = [];
  for (const row of rows) {
    const last = found.at(-1);
    if (last && row - last[1] < 40) last[1] = row;
    else found.push([row, row]);
  }
  return found.map(([from, to]) => `${from}-${to}`).join(" ");
}

function report(problems, ...line) {
  console.log(line.join("  "));
  problems.slice(0, 12).forEach((problem) => console.log(`    ${problem}`));
}

async function comparePage(chrome, site, name, folder) {
  const { path, board } = PAGES[name];
  for (const { width, suffix } of SIZES) {
    const drawn = await shoot(chrome, await boardAddress(board + suffix, folder), width);
    const built = await shoot(chrome, site + path, width);
    const { share, bands } = await differences(drawn, built, width, join(OUT, `${name}-${width}.png`));
    const lost = drawn.text.filter((line) => !built.text.includes(line)).map((line) => `- ${line}`);
    const added = built.text.filter((line) => !drawn.text.includes(line)).map((line) => `+ ${line}`);
    report([...lost, ...added], name.padEnd(10), String(width).padStart(4), `height ${drawn.height} / ${built.height}`, `${share.toFixed(3)} %`, bands);
  }
}

async function checkPage(chrome, site, name) {
  for (const width of ALONE) {
    const page = await chrome.open(site + PAGES[name].path, width);
    await page.run(freeze, MOMENT);
    const out = await page.run(leaving);
    const moving = await page.run(unsteady);
    report([...moving, ...out], name.padEnd(10), String(width).padStart(4), `blocks changing height: ${moving.length}`, `texts off screen: ${out.length}`);
    await page.close();
  }
}

const names = process.argv.length > 2 ? process.argv.slice(2) : Object.keys(PAGES);
const site = await serveSite();
const chrome = await openChrome();
const folder = await mkdtemp(join(tmpdir(), "souffle-boards-"));
try {
  await mkdir(OUT, { recursive: true });
  console.log(`Page, width, height expected / obtained, share of pixels that differ at ${MOMENT} ms, and where`);
  for (const name of names) await comparePage(chrome, site.address, name, folder);
  console.log("\nAlone, at every width");
  for (const name of names) await checkPage(chrome, site.address, name);
} finally {
  await chrome.close();
  await site.stop();
  await rm(folder, { recursive: true, force: true });
}

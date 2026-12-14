// Run by sharing.sh, which says what it does. Each piece is photographed at rest, in its final state.
import { mkdir, readdir, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import sharp from "sharp";
import { openChrome } from "./chrome.mjs";
import { serveSite } from "./site.mjs";

const OUT = fileURLToPath(new URL("../public/partage/", import.meta.url));
const SIZE = { width: 1200, height: 630 };

/** In the page: nothing but the cover of one article, at the size of the picture. */
const showCover = (address, { width, height }) => {
  const cover = document.querySelector(`a[href="${address}"] .cover`);
  document.documentElement.style.setProperty("--zoom", "1");
  document.body.replaceChildren(cover);
  cover.style.cssText = `width:${width}px;height:${height}px;border-radius:0`;
};

async function draw(chrome, url, name, prepare) {
  const page = await chrome.open(url, SIZE.width, { reducedMotion: true });
  await prepare?.(page);
  const picture = await page.picture(SIZE.height);
  await writeFile(join(OUT, `${name}.png`), await sharp(picture).png({ palette: true }).toBuffer());
  await page.close();
  console.log(`public/partage/${name}.png`);
}

const site = await serveSite();
const chrome = await openChrome();
try {
  await rm(OUT, { recursive: true, force: true });
  await mkdir(OUT, { recursive: true });
  await draw(chrome, site.address, "souffle");
  const articles = (await readdir(new URL("../dist/blog/", import.meta.url))).filter((file) => file.endsWith(".html"));
  for (const file of articles) {
    const slug = file.replace(".html", "");
    await draw(chrome, `${site.address}/blog`, slug, (page) => page.run(showCover, `/blog/${slug}`, SIZE));
  }
} finally {
  await chrome.close();
  await site.stop();
}

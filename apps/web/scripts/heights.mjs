// How tall each built page is on a computer (1440 px) and on a phone (390 px), as JSON: the design canvas draws one board per page.
//   node scripts/heights.mjs > heights.json      { "dictee": { "1440": 7267, "390": 7051 }, … }
import { glob } from "node:fs/promises";
import { openChrome } from "./chrome.mjs";
import { serveSite } from "./site.mjs";

const WIDTHS = [1440, 390];
const bottom = () => Math.round([...document.querySelectorAll("footer")].at(-1).getBoundingClientRect().bottom + scrollY);

const heights = {};
const site = await serveSite();
const chrome = await openChrome();
try {
  for await (const file of glob("**/*.html", { cwd: new URL("../dist/", import.meta.url).pathname })) {
    const name = file.replace(/\.html$/, "");
    heights[name] = {};
    for (const width of WIDTHS) {
      const page = await chrome.open(`${site.address}/${name === "index" ? "" : name}`, width);
      heights[name][width] = await page.run(bottom);
      await page.close();
    }
  }
} finally {
  await chrome.close();
  await site.stop();
}
console.log(JSON.stringify(heights, null, 1));

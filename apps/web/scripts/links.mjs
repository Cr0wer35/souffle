// Every address written in the built site leads to something that was built: pages, pictures, anchors, sharing pictures.
import { access, glob, readFile } from "node:fs/promises";

const SITE = "https://souffle.mathis-fumel.fr";
const DIST = new URL("../dist/", import.meta.url);
const ADDRESS = /\b(?:href|src|content)="((?:\/|#|https:\/\/souffle\.mathis-fumel\.fr)[^"]*)"/g;

const exists = (path) => access(new URL(path, DIST)).then(() => true, () => false);

/** The file behind an address: /blog/x is blog/x.html, /blog is blog.html or blog/index.html. */
async function fileOf(path) {
  const name = decodeURI(path).replace(/^\/|\/$/g, "");
  for (const file of name ? [name, `${name}.html`, `${name}/index.html`] : ["index.html"]) {
    if (/\.\w+$/.test(file) && (await exists(file))) return file;
  }
}

const broken = [];
let checked = 0;
let waiting = 0;
for await (const page of glob("**/*.html", { cwd: DIST.pathname })) {
  const html = await readFile(new URL(page, DIST), "utf8");
  for (const [, address] of html.matchAll(ADDRESS)) {
    checked += 1;
    const [path, anchor] = address.replace(SITE, "").split("#");
    if (path === "" && anchor === "") waiting += 1;
    const file = path === "" ? page : await fileOf(path.split("?")[0]);
    const target = file?.endsWith(".html") && anchor ? await readFile(new URL(file, DIST), "utf8") : undefined;
    if (!file || (target && !target.includes(`id="${anchor}"`))) broken.push(`${page}: ${address}`);
  }
}

console.log(`${checked} addresses, ${broken.length} broken, ${waiting} buttons leading nowhere yet`);
if (broken.length > 0) {
  console.error([...new Set(broken)].join("\n"));
  process.exit(1);
}

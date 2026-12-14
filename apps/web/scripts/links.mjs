// Every address written in the built site leads to something that was built: pages, pictures, anchors, sharing pictures.
// The installer is not built here: whoever puts the site online puts it beside the pages.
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
const toFill = [];
/** Open to search engines: no passage may stay to be filled in any more. */
const isOpen = !(await readFile(new URL("../deploy/Caddyfile", import.meta.url), "utf8")).includes("X-Robots-Tag");
for await (const page of glob("**/*.html", { cwd: DIST.pathname })) {
  const html = await readFile(new URL(page, DIST), "utf8");
  const passages = html.match(/<mark>/g)?.length ?? 0;
  if (passages > 0) toFill.push(`${page} (${passages})`);
  for (const [, address] of html.matchAll(ADDRESS)) {
    checked += 1;
    const [path, anchor] = address.replace(SITE, "").split("#");
    if (path.startsWith("/installation/")) continue;
    if (path === "" && anchor === "") broken.push(`${page}: a button that leads nowhere`);
    const file = path === "" ? page : await fileOf(path.split("?")[0]);
    const target = file?.endsWith(".html") && anchor ? await readFile(new URL(file, DIST), "utf8") : undefined;
    if (!file || (target && !target.includes(`id="${anchor}"`))) broken.push(`${page}: ${address}`);
  }
}

console.log(`${checked} addresses, ${broken.length} broken`);
if (toFill.length > 0) console.log(`Passages still to fill in: ${toFill.join(", ")}`);
if (isOpen && toFill.length > 0) broken.push("the site is open to search engines with passages still to fill in");
if (broken.length > 0) {
  console.error([...new Set(broken)].join("\n"));
  process.exit(1);
}

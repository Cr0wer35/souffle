// @ts-nocheck
// Le menu des pages construites : à lancer après `bun run build`.
import { expect, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";

const DIST = new URL("../dist/", import.meta.url);
const MARKED = ["/tarifs", "/blog", "/dictee", "/correction", "/reunions"];
const pages = readdirSync(DIST, { recursive: true })
  .filter((file) => file.endsWith(".html"))
  .map((file) => `/${file.replace(/(^|\/)index\.html$|\.html$/, "")}`);

/** The addresses marked as the current page, in each of the two menus. */
function marks(page) {
  const file = page === "/" ? "index.html" : `${page.slice(1)}.html`;
  const nav = readFileSync(new URL(file, DIST), "utf8").match(/<nav[^>]*aria-label="Menu principal"[\s\S]*?<\/nav>/)?.[0];
  if (!nav) throw new Error(`${page}: no menu`);
  const menus = nav.split("<details");
  if (menus.length !== 2) throw new Error(`${page}: the phone's menu is not found`);
  return menus.map((menu) =>
    [...menu.matchAll(/<a\b[^>]*>/g)]
      .filter(([link]) => /\saria-current="page"/.test(link))
      .map(([link]) => link.match(/\shref="([^"]*)"/)?.[1]),
  );
}

for (const page of MARKED) {
  test(`${page} is marked in both menus`, () => {
    expect(marks(page)).toEqual([[page], [page]]);
  });
}

test("an article marks the blog in both menus", () => {
  const articles = pages.filter((page) => page.startsWith("/blog/"));
  expect(articles.length).toBeGreaterThan(0);
  for (const page of articles) expect({ page, marks: marks(page) }).toEqual({ page, marks: [["/blog"], ["/blog"]] });
});

test("the other pages mark nothing", () => {
  const others = pages.filter((page) => !MARKED.includes(page) && !page.startsWith("/blog/"));
  expect(others).toContain("/");
  for (const page of others) expect({ page, marks: marks(page) }).toEqual({ page, marks: [[], []] });
});

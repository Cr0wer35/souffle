import mdx from "@astrojs/mdx";
import sitemap from "@astrojs/sitemap";
import { defineConfig, fontProviders } from "astro/config";
import { readdirSync, readFileSync } from "node:fs";

// Les deux polices de l'app, réduites par packages/design/fonts/generate.py et servies par le site lui-même.
const font = (name, cssVariable, file, weight) => ({
  name,
  cssVariable,
  provider: fontProviders.local(),
  fallbacks: ["system-ui", "sans-serif"],
  options: { variants: [{ src: [new URL(`../../packages/design/fonts/${file}`, import.meta.url)], weight, style: "normal" }] },
});

// Le jour où chaque article a changé pour la dernière fois (`updated`, sinon `date`), lu dans son en-tête : le plan du site le
// donne aux moteurs de recherche. La configuration ne peut pas lire les collections, d'où cette lecture du fichier.
const BLOG = new URL("./src/content/blog/", import.meta.url);
const lastChanges = new Map(
  readdirSync(BLOG)
    .filter((file) => /\.mdx?$/.test(file))
    .map((file) => {
      const head = readFileSync(new URL(file, BLOG), "utf8").split(/^---$/m)[1] ?? "";
      const day = (key) => head.match(new RegExp(`^${key}:\\s*(\\d{4}-\\d{2}-\\d{2})`, "m"))?.[1];
      return [`/blog/${file.replace(/\.mdx?$/, "")}`, day("updated") ?? day("date")];
    })
    .filter(([, day]) => day),
);

export default defineConfig({
  // L'adresse du site. Aussi dans scripts/links.mjs et dans l'app (SouffleSite.swift) : les trois changent ensemble.
  site: "https://trysouffle.com",
  output: "static",
  integrations: [
    mdx(),
    sitemap({
      // Où l'on arrive après le formulaire Windows, et la page d'un ami invité : rien à y chercher.
      filter: (page) => !/\/windows\/(merci|confirme)$/.test(page) && !/\/invitation$/.test(page),
      serialize(item) {
        const day = lastChanges.get(new URL(item.url).pathname);
        return day ? { ...item, lastmod: new Date(day).toISOString() } : item;
      },
    }),
  ],
  // L'adresse est /dictee, sans barre à la fin ni redirection.
  trailingSlash: "never",
  build: { format: "file" },
  devToolbar: { enabled: false },
  // Aucun script écrit dans une page : le serveur n'accepte que des fichiers (deploy/Caddyfile).
  vite: { build: { assetsInlineLimit: 0 } },
  fonts: [
    font("Inter", "--font-inter", "inter.woff2", "100 900"),
    font("Bricolage Grotesque", "--font-bricolage", "bricolage-grotesque.woff2", "200 800"),
  ],
});

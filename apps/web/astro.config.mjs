import mdx from "@astrojs/mdx";
import sitemap from "@astrojs/sitemap";
import { defineConfig, fontProviders } from "astro/config";

// Les deux polices de l'app, réduites par packages/design/fonts/generate.py et servies par le site lui-même.
const font = (name, cssVariable, file, weight) => ({
  name,
  cssVariable,
  provider: fontProviders.local(),
  fallbacks: ["system-ui", "sans-serif"],
  options: { variants: [{ src: [new URL(`../../packages/design/fonts/${file}`, import.meta.url)], weight, style: "normal" }] },
});

export default defineConfig({
  // L'adresse du site. Aussi dans scripts/links.mjs et dans l'app (SouffleSite.swift) : les trois changent ensemble.
  site: "https://souffle.mathis-fumel.fr",
  output: "static",
  integrations: [mdx(), sitemap()],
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

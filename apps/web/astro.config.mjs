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
  output: "static",
  // L'adresse est /dictee, sans barre à la fin ni redirection.
  trailingSlash: "never",
  build: { format: "file" },
  devToolbar: { enabled: false },
  fonts: [
    font("Inter", "--font-inter", "inter.woff2", "100 900"),
    font("Bricolage Grotesque", "--font-bricolage", "bricolage-grotesque.woff2", "200 800"),
  ],
});

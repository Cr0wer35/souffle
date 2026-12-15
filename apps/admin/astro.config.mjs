import { defineConfig, fontProviders } from "astro/config";

import react from "@astrojs/react";
import tailwindcss from "@tailwindcss/vite";

// Les deux polices de l'app, réduites par packages/design/fonts/generate.py et servies par le back-office lui-même.
const font = (name, cssVariable, file, weight) => ({
  name,
  cssVariable,
  provider: fontProviders.local(),
  fallbacks: ["system-ui", "sans-serif"],
  options: { variants: [{ src: [new URL(`../../packages/design/fonts/${file}`, import.meta.url)], weight, style: "normal" }] },
});

export default defineConfig({
  output: "static",
  trailingSlash: "never",
  build: { format: "file" },
  devToolbar: { enabled: false },
  server: { port: 4322 },

  // En ligne, /v1/admin est servi sur la même adresse que les pages. Sur ce Mac, c'est l'API locale.
  vite: {
    server: { proxy: { "/v1": process.env.SOUFFLE_API ?? "http://127.0.0.1:8080" } },
    plugins: [tailwindcss()],
  },

  // Rien ne vient d'ailleurs, rien n'est écrit dans la page par un texte reçu. Les empreintes sont ajoutées par Astro.
  // Seules les balises <style> écrites en cours de route (le volet du téléphone, les graphiques) passent sans empreinte :
  // Mathis, 15 décembre 2026. Les scripts restent fermés, et les attributs `style` aussi.
  security: {
    csp: {
      directives: ["default-src 'none'", "img-src 'self' data:", "font-src 'self'", "connect-src 'self'", "base-uri 'none'", "form-action 'none'"],
      styleDirective: {
        resources: [
          { resource: "'self'", kind: "element" },
          { resource: "'unsafe-inline'", kind: "element" },
        ],
      },
    },
  },

  fonts: [
    font("Inter", "--font-inter", "inter.woff2", "100 900"),
    font("Bricolage Grotesque", "--font-bricolage", "bricolage-grotesque.woff2", "200 800"),
  ],

  integrations: [react()],
});
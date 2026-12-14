import type { APIContext } from "astro";

// Ouvert aux moteurs : c'est le serveur qui dit « noindex » (deploy/Caddyfile), et il faut pouvoir lire une page pour le savoir.
export const GET = ({ site }: APIContext) => new Response(`User-agent: *\nAllow: /\n\nSitemap: ${new URL("/sitemap-index.xml", site)}\n`);

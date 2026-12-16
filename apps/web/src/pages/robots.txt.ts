import type { APIContext } from "astro";

// Ouvert à tous les moteurs (Mathis, 2026-12-16).
export const GET = ({ site }: APIContext) => new Response(`User-agent: *\nAllow: /\n\nSitemap: ${new URL("/sitemap-index.xml", site)}\n`);

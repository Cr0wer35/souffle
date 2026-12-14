import type { APIContext } from "astro";

// Ouvert aux moteurs : c'est la page elle-même qui dit « noindex », et il faut pouvoir la lire pour le savoir.
export const GET = ({ site }: APIContext) => new Response(`User-agent: *\nAllow: /\n\nSitemap: ${new URL("/sitemap-index.xml", site)}\n`);

import { defineCollection } from "astro:content";
import { glob } from "astro/loaders";
import { z } from "astro/zod";
import { CLUSTER_SLUGS } from "./components/clusters";

/** One article is one file of src/content/blog: its name is its address. `.mdx` when it uses the drawings of `sections/article/pieces`. */
const blog = defineCollection({
  loader: glob({ base: "./src/content/blog", pattern: "*.{md,mdx}" }),
  schema: z.strictObject({
    title: z.string().max(60),
    /** What a search engine shows under the title. */
    description: z.string().min(70).max(160),
    /** What the reader will be able to do, on the card. */
    text: z.string().max(90),
    subject: z.enum(["Sur Mac", "Sans fautes", "Mails", "Réunions", "Dicter"]),
    /** The subject it belongs to, whose page it links up to (src/components/clusters.ts). */
    cluster: z.enum(CLUSTER_SLUGS),
    drawing: z.enum(["accent", "swap", "note", "lines", "wave", "quotes", "struck", "checks"]),
    ground: z.enum(["lime", "pale", "dark"]),
    date: z.date(),
    updated: z.date().optional(),
    /** The article to read first, above the others. One at a time. */
    front: z.boolean().default(false),
    /** Seen on this Mac with `make web`, never in the built site. */
    draft: z.boolean().default(false),
    sources: z.array(z.strictObject({ name: z.string(), href: z.url() })).default([]),
  }),
});

/** The legal pages: one Markdown file each. `<mark>` is a passage still to be filled, counted by `bun run test`. */
const legal = defineCollection({
  loader: glob({ base: "./src/content/legal", pattern: "*.md" }),
  schema: z.strictObject({ title: z.string(), description: z.string().min(70).max(160), date: z.date() }),
});

export const collections = { blog, legal };

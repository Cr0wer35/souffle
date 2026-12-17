// The subjects of the site, each with the page that says the most about it (its pillar). Every article belongs to one
// (`cluster` in src/content.config.ts): it links up to that page and to two others of the same subject, and the pillar
// lists them. A pillar can be an article while the subject has no page of its own.

export const CLUSTER_SLUGS = ["dictee", "correction", "reunions", "typographie", "accessibilite"] as const;

export type ClusterSlug = (typeof CLUSTER_SLUGS)[number];

export interface Cluster {
  slug: ClusterSlug;
  name: string;
  /** The page that says the most about the subject. */
  pillar: string;
  /** The words of the link that leads up to it, at the end of an article. */
  up: string;
}

export const CLUSTERS: Record<ClusterSlug, Cluster> = {
  dictee: { slug: "dictee", name: "La dictée vocale sur Mac", pillar: "/dictee", up: "Tout sur la dictée vocale sur Mac" },
  correction: { slug: "correction", name: "Le correcteur d’orthographe", pillar: "/correction", up: "Tout sur le correcteur en direct" },
  reunions: { slug: "reunions", name: "Le compte rendu de réunion", pillar: "/reunions", up: "Tout sur les comptes rendus de réunion" },
  typographie: {
    slug: "typographie",
    name: "Le français bien écrit sur Mac",
    pillar: "/blog/guillemets-francais-mac",
    up: "Les guillemets et les espaces du français sur Mac",
  },
  accessibilite: {
    slug: "accessibilite",
    name: "Écrire sans se battre avec le clavier",
    pillar: "/pourquoi-souffle",
    up: "Écrire sans se battre avec le clavier",
  },
};

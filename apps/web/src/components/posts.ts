// The articles of the blog: src/content/blog, one Markdown file each.
import { type CollectionEntry, getCollection } from "astro:content";
import { type Cluster, type ClusterSlug, CLUSTERS } from "./clusters";

export type Post = CollectionEntry<"blog">;

const WORDS_PER_MINUTE = 220;
const MINUTES = ["Une minute", "Deux minutes", "Trois minutes", "Quatre minutes", "Cinq minutes", "Six minutes", "Sept minutes"];

/** The newest first. A draft is only there while writing (`make web`). */
export async function allPosts(): Promise<Post[]> {
  const posts = await getCollection("blog", ({ data }) => import.meta.env.DEV || !data.draft);
  return posts.sort((a, b) => b.data.date.valueOf() - a.data.date.valueOf() || a.id.localeCompare(b.id));
}

/** The one to read first, then the others. */
export function frontAndRest(posts: Post[]): { front: Post | undefined; rest: Post[] } {
  const front = posts.find(({ data }) => data.front) ?? posts[0];
  return { front, rest: posts.filter((post) => post !== front) };
}

/** Two other articles, those on the same subject first; never those already linked at the end of the article. */
export function readNext(post: Post, posts: Post[], linked: Post[] = []): Post[] {
  const others = posts.filter((other) => other.id !== post.id && !linked.includes(other));
  const isClose = ({ data }: Post) => data.subject === post.data.subject;
  return [...others.filter(isClose), ...others.filter((other) => !isClose(other))].slice(0, 2);
}

export const address = ({ id }: Post) => `/blog/${id}`;

/** The published articles of a subject, newest first: never a draft, even with `make web`. */
export const ofCluster = (cluster: ClusterSlug, posts: Post[]) => posts.filter(({ data }) => !data.draft && data.cluster === cluster);

/** At the end of an article: the page of its subject, unless it is that page, and two other articles of the same subject. */
export function cocoon(post: Post, posts: Post[]): { up: Cluster | undefined; siblings: Post[] } {
  const cluster = CLUSTERS[post.data.cluster];
  const isPillar = (other: Post) => address(other) === cluster.pillar;
  const siblings = ofCluster(cluster.slug, posts).filter((other) => other.id !== post.id && !isPillar(other));
  return { up: isPillar(post) ? undefined : cluster, siblings: siblings.slice(0, 2) };
}

export const picture = ({ id }: Post) => `/partage/${id}.png`;

export const lastChange = ({ data }: Post) => data.updated ?? data.date;

export function readingTime({ body = "" }: Post): string {
  const minutes = Math.max(1, Math.round(body.split(/\s+/).length / WORDS_PER_MINUTE));
  return `${MINUTES[minutes - 1] ?? `${minutes} minutes`} de lecture`;
}

export const inFrench = (date: Date) => date.toLocaleDateString("fr-FR", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });

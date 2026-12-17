import rss from "@astrojs/rss";
import type { APIContext } from "astro";
import { address, allPosts } from "../../components/posts";

export async function GET({ site }: APIContext) {
  const posts = await allPosts();
  return rss({
    title: "Le blog de Souffle",
    description: "Mieux écrire, sans y passer la soirée.",
    site: site!,
    trailingSlash: false,
    customData: "<language>fr</language>",
    items: posts.map((post) => ({ title: post.data.title, description: post.data.description, pubDate: post.data.date, link: address(post) })),
  });
}

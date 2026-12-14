// The articles of the blog, until each one is a Markdown file (tasks/site/plan.md, phase 2).
export type Drawing = "accent" | "swap" | "note" | "lines" | "wave" | "quotes" | "struck";

export interface Post {
  subject: string;
  title: string;
  /** Ce que le lecteur saura faire. */
  text: string;
  drawing: Drawing;
  ground: "lime" | "pale" | "dark";
  /** Sans adresse : l'article n'est pas encore écrit. */
  href?: string;
}

export const ACCENTS: Post = {
  subject: "Sur Mac",
  title: "É, À, Ç : les majuscules accentuées sur Mac",
  text: "Une touche, une lettre, et c’est réglé pour la vie.",
  drawing: "accent",
  ground: "lime",
  href: "/blog/majuscules-accentuees-mac",
};

export const A_OR_A: Post = {
  subject: "Sans fautes",
  title: "« a » ou « à » : la règle en dix secondes",
  text: "Remplacez par « avait ». Si la phrase tient debout, pas d’accent.",
  drawing: "swap",
  ground: "lime",
};

export const QUOTES: Post = {
  subject: "Sur Mac",
  title: "Où se cachent les guillemets « français » ?",
  text: "Sous la touche è. On vous montre, et on explique les espaces.",
  drawing: "quotes",
  ground: "lime",
};

export const POSTS: Post[] = [
  A_OR_A,
  {
    subject: "Mails",
    title: "Le mot d’absence pour l’école, en trois phrases",
    text: "Qui, quand, pourquoi. Un modèle à recopier, un autre à dire tout haut.",
    drawing: "note",
    ground: "pale",
  },
  {
    subject: "Réunions",
    title: "Un compte rendu que les gens lisent vraiment",
    text: "Trois titres, dix lignes. Le reste, personne ne le lira, et c’est normal.",
    drawing: "lines",
    ground: "dark",
  },
  {
    subject: "Dicter",
    title: "Dicter un mail sans qu’il ait l’air dicté",
    text: "Commencez par la fin : ce que vous attendez de l’autre.",
    drawing: "wave",
    ground: "dark",
  },
  QUOTES,
  {
    subject: "Sans fautes",
    title: "« Comme même » n’existe pas. Quand même !",
    text: "Pourquoi on l’entend partout, et l’astuce pour ne plus hésiter.",
    drawing: "struck",
    ground: "pale",
  },
];

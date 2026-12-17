// What is said, word by word, then what is written: the loop of the hero, drawn once for a computer and once for a phone.
import type { App } from "../../components/apps";

/** A « lost » word is dropped before the mouth: it never reaches the message. */
export type Word = [text: string, x: number, y: number, tilt: number, size: number, fate?: "lost"];

export interface Phrase {
  words: Word[];
  card: { app: App; lines: string[]; x: number; y: number; tilt: number };
}

const MAIL = { app: "mail", lines: ["Bonjour Claire,", "On se voit jeudi à 14 h ?"] } satisfies Partial<Phrase["card"]>;
const SLACK = { app: "slack", lines: ["J’ai 10 minutes de retard,", "commencez sans moi"] } satisfies Partial<Phrase["card"]>;
const NOTES = { app: "notes", lines: ["• Acheter du pain", "• Rappeler Léa", "• Réserver le train"] } satisfies Partial<Phrase["card"]>;

export const WIDE: Phrase[] = [
  {
    words: [
      ["euh", 96, 372, -10, 46, "lost"],
      ["bonjour Claire", 190, 424, 4, 54],
      ["on se voit", 60, 520, -5, 58],
      ["mardi", 392, 520, 7, 46, "lost"],
      ["non", 70, 640, 9, 44, "lost"],
      ["jeudi", 226, 620, -4, 66],
      ["à quatorze heures", 120, 738, 3, 44],
    ],
    card: { ...MAIL, x: 930, y: 372, tilt: 2 },
  },
  {
    words: [
      ["du coup", 70, 400, 6, 48, "lost"],
      ["j’ai dix minutes", 150, 470, -4, 52],
      ["de retard", 80, 560, 4, 60],
      ["enfin", 420, 590, -9, 42, "lost"],
      ["commencez", 150, 668, -5, 58],
      ["sans moi", 330, 742, 5, 48],
    ],
    card: { ...SLACK, x: 980, y: 512, tilt: -2 },
  },
  {
    words: [
      ["alors", 110, 384, 8, 44, "lost"],
      ["acheter du pain", 150, 440, -3, 54],
      ["rappeler Léa", 70, 556, 5, 58],
      ["et puis", 410, 556, -8, 44, "lost"],
      ["réserver", 150, 664, -6, 62],
      ["le train", 360, 730, 4, 52],
    ],
    card: { ...NOTES, x: 1010, y: 668, tilt: 1.5 },
  },
];

export const PHONE: Phrase[] = [
  {
    words: [
      ["euh", 24, 424, -8, 26, "lost"],
      ["bonjour Claire", 112, 440, 3, 31],
      ["on se voit", 18, 494, -4, 31],
      ["mardi", 262, 500, 7, 26, "lost"],
      ["jeudi", 22, 572, -6, 36],
      ["14 heures", 250, 580, 5, 27],
    ],
    card: { ...MAIL, x: 62, y: 738, tilt: 2 },
  },
  {
    words: [
      ["du coup", 28, 420, 5, 27, "lost"],
      ["j’ai dix minutes", 118, 452, -3, 30],
      ["de retard", 22, 520, 4, 32],
      ["enfin", 286, 520, -8, 26, "lost"],
      ["commencez", 18, 600, -5, 27],
      ["sans moi", 254, 596, 5, 28],
    ],
    card: { ...SLACK, x: 44, y: 742, tilt: -2 },
  },
  {
    words: [
      ["alors", 24, 424, 7, 26, "lost"],
      ["acheter du pain", 116, 440, -3, 30],
      ["rappeler Léa", 18, 506, 4, 30],
      ["et puis", 276, 504, -8, 25, "lost"],
      ["réserver", 18, 588, -6, 31],
      ["le train", 268, 586, 5, 30],
    ],
    card: { ...NOTES, x: 84, y: 728, tilt: 1.5 },
  },
];

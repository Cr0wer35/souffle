// The three products: the same name, icon and address in the menu, on the home page and in the footer.
import type { IconName } from "./icons";

export interface Product {
  name: string;
  text: string;
  /** The app's own icon for it (`icons.ts`). */
  icon: IconName;
  href: string;
}

export const DICTATION: Product = {
  name: "Dictée",
  text: "Parlez, le texte s’écrit là où est le curseur.",
  icon: "dictation",
  href: "/dictee",
};

export const CORRECTION: Product = {
  name: "Correction en direct",
  text: "Les fautes se corrigent pendant que vous tapez.",
  icon: "correction",
  href: "/correction",
};

export const MEETINGS: Product = {
  name: "Réunions",
  text: "La transcription et le compte rendu, sans robot dans l’appel.",
  icon: "meetings",
  href: "/reunions",
};

export const PRODUCTS = [DICTATION, CORRECTION, MEETINGS];

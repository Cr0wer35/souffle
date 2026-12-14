// The three products: the same name, sign and address in the menu, on the home page and in the footer.
export interface Product {
  name: string;
  text: string;
  /** Path drawn on a 24-point grid. */
  sign: string;
  href: string;
}

export const DICTATION: Product = {
  name: "Dictée",
  text: "Parlez, le texte s’écrit là où est le curseur.",
  sign: "M5 5v14M9 12h2M14 8v8M19 10v4",
  href: "/dictee",
};

export const CORRECTION: Product = {
  name: "Correction en direct",
  text: "Les fautes se corrigent pendant que vous tapez.",
  sign: "M4 7h12M4 12h8M13 17l3 3 5-6",
  href: "/correction",
};

export const MEETINGS: Product = {
  name: "Réunions",
  text: "La transcription et le compte rendu, sans robot dans l’appel.",
  sign: "M4 5h16v11H11l-4 4v-4H4zM8 10.5h8",
  href: "/reunions",
};

export const PRODUCTS = [DICTATION, CORRECTION, MEETINGS];

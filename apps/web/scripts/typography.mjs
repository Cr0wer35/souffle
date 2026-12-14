// French spaces: the ones inside « », before : ; ? ! € %, in « 14 h » and « 1 000 » never let go of their word.
// Without argument, names the lines at fault. With --fix, corrects the articles.
import { readFile, writeFile } from "node:fs/promises";
import { glob } from "node:fs/promises";

const NBSP = " ";
const FAULTS = [
  [/« /g, `«${NBSP}`],
  [/ ([»;:?!€%](?=[\s.,)»*<"]|$))/gm, `${NBSP}$1`],
  [/(\d) (?=h\b|\d{3}\b)/g, `$1${NBSP}`],
];

// Ce que le lecteur ne voit pas : adresses, pièces, réglages de l'en-tête.
const isText = (line) => !/^\s*(href|drawing|ground|date|updated):/.test(line);
const mended = (line) => (isText(line) ? FAULTS.reduce((text, [fault, right]) => text.replace(fault, right), line) : line);

const fix = process.argv.includes("--fix");
let faults = 0;
for await (const file of glob("src/content/**/*.{md,mdx}")) {
  const lines = (await readFile(file, "utf8")).split("\n");
  const right = lines.map(mended);
  const wrong = lines.flatMap((line, i) => (line === right[i] ? [] : [i + 1]));
  if (wrong.length === 0) continue;
  if (fix) await writeFile(file, right.join("\n"));
  else {
    faults += wrong.length;
    console.error(`${file}: ordinary space where French wants a non-breaking one, lines ${wrong.join(", ")}`);
  }
}
if (faults > 0) {
  console.error("Run: npm run typography");
  process.exit(1);
}

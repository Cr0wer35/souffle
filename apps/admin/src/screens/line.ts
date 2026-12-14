import { dayName, seconds } from "../lib/words";

type Day = { day: string; median_ms: number | null };

const SVG = "http://www.w3.org/2000/svg";
/** In milliseconds: the first that leaves at most four lines. */
const STEPS = [100, 200, 500, 1000, 2000, 5000, 10_000, 30_000];

/** Time per day, from zero. A day without any breaks the line; a day alone between two such is a point. */
export function drawLine(place: HTMLElement, days: Day[]): void {
  const most = Math.max(1, ...days.map((day) => day.median_ms ?? 0));
  const step = STEPS.find((one) => most / one <= 4) ?? most;
  const top = Math.ceil(most / step) * step;
  const height = (value: number) => (value / top) * 100;
  const path = document.createElementNS(SVG, "path");
  path.setAttribute("d", days.map((_, index) => move(days, index, height)).join(""));
  const svg = document.createElementNS(SVG, "svg");
  svg.setAttribute("viewBox", "0 0 100 100");
  svg.setAttribute("preserveAspectRatio", "none");
  svg.append(path);
  place.ariaLabel = `Temps de mise au propre par jour, ${days.length} jours. Le plus long : ${seconds(most)} s.`;
  place.replaceChildren(...rules(top, step, height), svg, ...days.map((day, index) => point(days, day, index, height)));
}

function move(days: Day[], index: number, height: (value: number) => number): string {
  const value = days[index]!.median_ms;
  if (value === null) return "";
  const joins = index > 0 && days[index - 1]!.median_ms !== null;
  return `${joins ? "L" : "M"}${((index + 0.5) / days.length) * 100} ${100 - height(value)}`;
}

function rules(top: number, step: number, height: (value: number) => number): HTMLElement[] {
  return Array.from({ length: Math.round(top / step) + 1 }, (_, index) => {
    const rule = document.createElement("u");
    rule.style.setProperty("--at", `${height(index * step)}%`);
    rule.dataset["said"] = `${seconds(index * step)} s`;
    return rule;
  });
}

function point(days: Day[], { day, median_ms }: Day, index: number, height: (value: number) => number): HTMLElement {
  const place = document.createElement("i");
  if (median_ms !== null) {
    const alone = days[index - 1]?.median_ms == null && days[index + 1]?.median_ms == null;
    place.classList.toggle("seen", alone || index === days.length - 1);
    place.style.setProperty("--at", `${height(median_ms)}%`);
    place.dataset["said"] = `${dayName(day)} : ${seconds(median_ms)} s`;
  }
  const every = Math.ceil(days.length / 5);
  const before = days.length - 1 - index;
  if (before % every === 0) {
    const name = document.createElement("b");
    name.classList.toggle("spare", (before / every) % 2 === 1);
    name.textContent = dayName(day);
    place.append(name);
  }
  return place;
}

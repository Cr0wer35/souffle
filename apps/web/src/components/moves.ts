/** One step of an animation: the second at which it is reached, and its CSS. */
export type Step = [second: number, css: string];

/** Keyframes written in seconds: easier to keep in step with each other than percentages. */
export function moves(name: string, total: number, steps: Step[]): string {
  const frames = steps.map(([second, css]) => `${((second / total) * 100).toFixed(2)}%{${css}}`);
  return `@keyframes ${name}{${frames.join("")}}`;
}

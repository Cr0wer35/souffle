// Filling a page. Everything received goes through `textContent`: what a person wrote can never become HTML.

export function find<T extends HTMLElement = HTMLElement>(selector: string, root: ParentNode = document): T {
  const found = root.querySelector<T>(selector);
  if (!found) throw new Error(`nothing matches ${selector}`);
  return found;
}

/** Writes each text in the piece marked `data-put` with its name. */
export function put(root: ParentNode, texts: Record<string, string>): void {
  for (const [name, text] of Object.entries(texts)) find(`[data-put="${name}"]`, root).textContent = text;
}

/** A copy of a `<template>` that holds one element. */
export function copy(template: string): HTMLElement {
  const first = find<HTMLTemplateElement>(template).content.firstElementChild;
  return first!.cloneNode(true) as HTMLElement;
}

/** Reads then shows, now and at each « Réessayer ». Asked again before the answer, only the last one is shown. */
export function screen<T>(read: () => Promise<T>, show: (data: T) => void): () => Promise<void> {
  const main = find(".screen");
  let last = 0;
  const run = async () => {
    const mine = ++last;
    main.dataset["state"] = "loading";
    const data = await read().then((value) => ({ value }), () => undefined);
    if (mine !== last) return;
    if (data) show(data.value);
    main.dataset["state"] = data ? "ready" : "failed";
  };
  find("[data-retry]").addEventListener("click", () => void run());
  void run();
  return run;
}

/** Runs at each new choice of the days. */
export function onPeriod(run: () => Promise<void>): void {
  for (const choice of document.querySelectorAll("[name=period]")) choice.addEventListener("change", () => void run());
}

export function showWaiting(count: number): void {
  const badge = find("[data-waiting]");
  badge.textContent = String(count);
  badge.hidden = count === 0;
}

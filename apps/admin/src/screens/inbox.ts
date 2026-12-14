import { readInbox, settle, type Feedback } from "../lib/api";
import { copy, find, put, screen, showWaiting } from "../lib/dom";
import { account, KINDS, when } from "../lib/words";

type Shown = "waiting" | "settled" | "all";

const reader = find("[data-reader]");
const settleButton = find<HTMLButtonElement>("[data-settle]");
let received: Feedback[] = [];
let waiting = 0;
let open: Feedback | undefined;

const shown = () => find<HTMLInputElement>("[name=shown]:checked").value as Shown;
const listed = () => received.filter((one) => shown() === "all" || (shown() === "waiting") === !one.settled_at);

function showList(): void {
  const rows = listed();
  if (!open || !rows.includes(open)) open = rows[0];
  find("[data-option=waiting]").textContent = waiting ? `À lire, ${waiting}` : "À lire";
  showWaiting(waiting);
  find("[data-nothing]").hidden = rows.length > 0;
  find("[data-list]").replaceChildren(...rows.map(row));
  showOpen();
}

function row(one: Feedback): HTMLElement {
  const item = copy("#row");
  put(item, { kind: KINDS[one.kind].label, when: when(one.created_at), message: one.message });
  find("[data-put=kind]", item).dataset["tone"] = KINDS[one.kind].tone;
  item.ariaCurrent = String(one === open);
  item.addEventListener("click", () => {
    open = one;
    for (const other of item.parentElement!.children) other.ariaCurrent = String(other === item);
    showOpen();
    // Sur un téléphone, le message est sous la liste.
    if (reader.offsetTop > item.offsetTop + item.offsetHeight) reader.scrollIntoView({ behavior: "smooth" });
  });
  return item;
}

function showOpen(): void {
  reader.hidden = !open;
  if (!open) return;
  const { kind, message, email, app_version, os_version, created_at, settled_at } = open;
  put(reader, { kind: KINDS[kind].label, message, email, app: app_version, os: os_version, account: account(open), when: when(created_at) });
  find("[data-put=kind]", reader).dataset["tone"] = KINDS[kind].tone;
  settleButton.textContent = settled_at ? "Réglé" : "C’est réglé";
  settleButton.disabled = settled_at !== null;
  find("[data-problem]").hidden = true;
  find<HTMLAnchorElement>("[data-answer]").href = answer(email, message);
}

/** Mathis's own mail app, with the message quoted. */
function answer(email: string, message: string): string {
  const quoted = message.split("\n").map((line) => `> ${line}`).join("\n");
  return `mailto:${encodeURIComponent(email)}?subject=${encodeURIComponent("Votre avis sur Souffle")}&body=${encodeURIComponent(`Bonjour,\n\n\n\n${quoted}\n`)}`;
}

settleButton.addEventListener("click", async () => {
  const one = open;
  if (!one) return;
  settleButton.disabled = true;
  try {
    await settle(one.id);
    one.settled_at = new Date().toISOString();
    waiting -= 1;
    showList();
  } catch {
    settleButton.disabled = false;
    find("[data-problem]").hidden = false;
  }
});

for (const choice of document.querySelectorAll("[name=shown]")) choice.addEventListener("change", showList);

screen(readInbox, (inbox) => {
  ({ feedback: received, waiting } = inbox);
  open = received.find((one) => `#${one.id}` === location.hash);
  if (open?.settled_at) find<HTMLInputElement>("[name=shown][value=all]").checked = true;
  showList();
});

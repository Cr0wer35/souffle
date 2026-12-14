import { readPeople, type Person } from "../lib/api";
import { copy, find, put, screen } from "../lib/dom";
import { account, count, money, people as named, PLAN_TONES, when } from "../lib/words";

const search = find<HTMLInputElement>("[data-search]");
let everyone: Person[] = [];
let total = 0;

function showList(): void {
  const asked = search.value.trim().toLowerCase();
  const found = everyone.filter(({ email }) => email.toLowerCase().includes(asked));
  find("[data-rows]").replaceChildren(...found.map(row));
  find("[data-nobody]").hidden = found.length > 0;
  const among = total > everyone.length ? ` Les ${count(everyone.length)} dernières à s’en être servi sont ici.` : "";
  put(document, { total: `${named(total)}.${among}` });
}

function row(person: Person): HTMLElement {
  const line = copy("#person");
  put(line, {
    email: person.email,
    plan: account(person),
    last: person.last_used_at ? when(person.last_used_at) : "jamais",
    dictations: count(person.dictations),
    cost: `${money(person.estimated_cost_eur)} €`,
  });
  find("[data-put=plan]", line).dataset["tone"] = PLAN_TONES[person.plan];
  return line;
}

search.addEventListener("input", showList);
screen(readPeople, (answer) => {
  ({ people: everyone, total } = answer);
  showList();
});

import { readInbox, readStats, type Feedback, type Inbox, type Stats } from "../lib/api";
import { copy, find, onPeriod, put, screen, showWaiting } from "../lib/dom";
import { count, KINDS, lastDays, length, money, people, when } from "../lib/words";
import { drawColumns } from "./columns";

async function read(): Promise<{ days: number; stats: Stats; inbox: Inbox }> {
  const days = Number(find<HTMLInputElement>("[name=period]:checked").value);
  const { from, to } = lastDays(days);
  const [stats, inbox] = await Promise.all([readStats(from, to), readInbox()]);
  return { days, stats, inbox };
}

function show({ days, stats, inbox }: Awaited<ReturnType<typeof read>>): void {
  const over = `sur ${days} jours`;
  const [today, yesterday] = [stats.days.at(-1)!, stats.days.at(-2)!];
  const [time, unit] = length(stats.days.reduce((sum, day) => sum + day.dictation_seconds, 0));
  const each = stats.estimated_cost_eur / Math.max(1, stats.active_accounts);
  put(document, {
    today: count(today.active_accounts),
    "today-note": `hier : ${count(yesterday.active_accounts)}`,
    accounts: count(stats.accounts_created),
    "accounts-note": over,
    time,
    "time-unit": unit,
    "time-note": over,
    cost: money(stats.estimated_cost_eur),
    "cost-unit": "€",
    "cost-note": `${money(each)} € par personne`,
    used: `${people(stats.active_accounts)} ${over}`,
  });
  drawColumns(find("[data-columns]"), stats.days);
  showBudget(stats.budget_today);
  showPaying(stats.paying);
  showCosts(stats);
  showWaiting(inbox.waiting);
  showFeedback(inbox.feedback.filter((one) => !one.settled_at).slice(0, 3));
}

function showBudget({ spent_microdollars, limit_microdollars }: Stats["budget_today"]): void {
  const [spent, limit] = [spent_microdollars / 1e6, limit_microdollars / 1e6];
  find("[data-meter]").style.setProperty("--used", `${Math.min(100, (spent / Math.max(limit, 0.01)) * 100)}%`);
  put(document, { budget: `${money(spent)} $ sur ${count(limit)} $.` });
}

function showPaying(paying: Stats["paying"]): void {
  put(document, {
    monthly: money(paying.monthly_cents / 100),
    month: count(paying.month),
    year: count(paying.year),
    lifetime: `${count(paying.lifetime)} sur 100`,
    once: `${money(paying.lifetime_cents / 100)} €`,
    refused: count(paying.card_refused),
  });
}

/** In euros, at the rate the server used for the total. */
function showCosts({ cost_by_access, cost_microdollars, estimated_cost_eur }: Stats): void {
  const all = Math.max(cost_microdollars, 1);
  for (const [access, cost] of Object.entries(cost_by_access)) {
    put(document, { [`cost-${access}`]: `${money((cost / all) * estimated_cost_eur)} €` });
    find(`[data-share=${access}]`).style.setProperty("--used", `${(cost / all) * 100}%`);
  }
}

function showFeedback(waiting: Feedback[]): void {
  find("[data-nothing]").hidden = waiting.length > 0;
  const lines = waiting.map((one) => {
    const line = copy("#line") as HTMLAnchorElement;
    line.href = `/retours#${one.id}`;
    put(line, { kind: KINDS[one.kind].label, message: one.message, when: when(one.created_at) });
    find("[data-put=kind]", line).dataset["tone"] = KINDS[one.kind].tone;
    return line;
  });
  find("[data-lines]").replaceChildren(...lines);
}

onPeriod(screen(read, show));

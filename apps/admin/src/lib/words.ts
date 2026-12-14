// Numbers, dates and names as they are said in French. The days are those of Paris, like the server's.
import type { Feedback, Kind } from "./api";

const ZONE = "Europe/Paris";
const DAY = 86_400_000;

const isoDay = new Intl.DateTimeFormat("sv-SE", { timeZone: ZONE });
const hour = new Intl.DateTimeFormat("fr-FR", { timeZone: ZONE, hour: "numeric", minute: "2-digit" });
const weekday = new Intl.DateTimeFormat("fr-FR", { timeZone: ZONE, weekday: "long" });
const shortDay = new Intl.DateTimeFormat("fr-FR", { timeZone: ZONE, day: "numeric", month: "short" });
const whole = new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 0 });
const cents = new Intl.NumberFormat("fr-FR", { minimumFractionDigits: 2, maximumFractionDigits: 2 });

/** The last `count` days, today included, as the API wants them. */
export function lastDays(count: number, now = new Date()): { from: string; to: string } {
  const to = isoDay.format(now);
  // À midi UTC, un changement d'heure ne fait jamais sauter un jour.
  const from = new Date(Date.parse(`${to}T12:00:00Z`) - (count - 1) * DAY);
  return { from: isoDay.format(from), to };
}

export function dayName(day: string): string {
  return shortDay.format(new Date(`${day}T12:00:00Z`));
}

/** « 9:42 », « hier », « samedi », « 3 déc. ». */
export function when(instant: string, now = new Date()): string {
  const date = new Date(instant);
  const noon = (moment: Date) => Date.parse(`${isoDay.format(moment)}T12:00:00Z`);
  const days = Math.round((noon(now) - noon(date)) / DAY);
  if (days <= 0) return hour.format(date);
  if (days === 1) return "hier";
  return days < 7 ? weekday.format(date) : shortDay.format(date);
}

export const count = (value: number) => whole.format(value);
export const money = (value: number) => cents.format(value);
export const people = (value: number) => `${count(value)} ${value > 1 ? "personnes" : "personne"}`;

/** A length of time: the number, then its unit. */
export function length(seconds: number): [string, string] {
  return seconds < 3600 ? [count(seconds / 60), "min"] : [count(seconds / 3600), "h"];
}

export const KINDS: Record<Kind, { label: string; tone: "red" | "sun" | "lime" }> = {
  bug: { label: "Ne marche pas", tone: "red" },
  idea: { label: "Idée", tone: "sun" },
  love: { label: "Aime bien", tone: "lime" },
};

/** What the account is today, not when the person wrote. */
export function account({ plan, trial_ends_at }: Pick<Feedback, "plan" | "trial_ends_at">, now = Date.now()): string {
  if (plan === "free") return "offert";
  if (plan === "blocked") return "bloqué";
  if (plan === "expired") return "essai fini";
  const days = Math.max(1, Math.ceil((Date.parse(trial_ends_at) - now) / DAY));
  return `essai, ${days} jour${days > 1 ? "s" : ""}`;
}

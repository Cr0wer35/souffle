// Numbers, dates and names as they are said in French. The days are those of Paris, like the server's.
import type { Invitation, Kind, Plan } from "./api";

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
  const days = daysBetween(date, now);
  if (days <= 0) return hour.format(date);
  if (days === 1) return "hier";
  return days < 7 ? weekday.format(date) : shortDay.format(date);
}

/** « aujourd’hui à 9:42 », « hier à 9:42 », « le 3 déc. à 9:42 ». */
export function moment(instant: string, now = new Date()): string {
  const date = new Date(instant);
  const days = daysBetween(date, now);
  const day = days <= 0 ? "aujourd’hui" : days === 1 ? "hier" : `le ${shortDay.format(date)}`;
  return `${day} à ${hour.format(date)}`;
}

/** Calendar days in Paris from `date` to `now`. */
function daysBetween(date: Date, now: Date): number {
  const noon = (moment: Date) => Date.parse(`${isoDay.format(moment)}T12:00:00Z`);
  return Math.round((noon(now) - noon(date)) / DAY);
}

export const count = (value: number) => whole.format(value);
export const money = (value: number) => cents.format(value);
/** « 12,40 € », the sign held to its number. */
export const euros = (value: number) => `${money(value)}\u00a0€`;
export const people = (value: number) => `${count(value)} ${value > 1 ? "personnes" : "personne"}`;

/** A length of time, rounded as it is said: the number, then its unit. */
export function length(seconds: number): [number, string] {
  return seconds < 3600 ? [Math.round(seconds / 60), "min"] : [Math.round(seconds / 3600), "h"];
}

/** « Comment avez-vous connu Souffle ? », in the app's order; a code this page does not know shows as it is. */
export const SOURCES: Record<string, string> = {
  google: "Google",
  word_of_mouth: "Un proche ou un collègue",
  linkedin: "LinkedIn",
  article: "Un article ou un blog",
  association: "Une association ou un professionnel de santé",
  other: "Autre",
  unsaid: "Non dit",
};

/** Why people leave, as the app and the site ask it. */
export const REASONS: Record<string, string> = {
  too_expensive: "Trop cher",
  little_use: "Je dicte peu",
  missing_feature: "Il manque quelque chose",
  works_badly: "Ça ne marche pas bien",
  other: "Autre",
  unsaid: "Non dit",
};

/** A share, rounded, the sign held to its number: « 42 % ». */
export const percent = (part: number, whole: number) => `${Math.round((part / Math.max(whole, 1)) * 100)}\u00a0%`;

export const KINDS: Record<Kind, { label: string; tone: "red" | "sun" | "lime" }> = {
  bug: { label: "Ne marche pas", tone: "red" },
  idea: { label: "Idée", tone: "sun" },
  love: { label: "Aime bien", tone: "lime" },
  dictation: { label: "Dictée fausse", tone: "red" },
};

/** « 0,58 », « 1,4 »: seconds, two digits that count. */
export function seconds(milliseconds: number): string {
  const value = milliseconds / 1000;
  return value.toLocaleString("fr-FR", { maximumFractionDigits: value < 1 ? 2 : 1 });
}

const FAILURES: Record<string, string> = {
  upstream_unavailable: "Service indisponible",
  daily_limit_reached: "Limite du jour atteinte",
  weekly_limit_reached: "Semaine gratuite utilisée",
  free_budget_reached: "Budget du jour épuisé",
  rate_limited: "Trop de demandes à la fois",
  invalid_request: "Demande refusée",
};

export const failure = (code: string) => FAILURES[code] ?? code;

export const PLAN_TONES: Record<Plan, "lime" | "sun" | "red" | ""> = { subscriber: "lime", lifetime: "lime", trial: "lime", friend: "sun", blocked: "red", free: "" };

/** What the account is now. */
export function account({ plan, trial_ends_at, free_until }: { plan: Plan; trial_ends_at: string; free_until?: string | null }, now = Date.now()): string {
  if (plan === "friend") return free_until ? `offert, jusqu’au ${shortDay.format(new Date(free_until))}` : "offert";
  if (plan === "blocked") return "bloqué";
  if (plan === "subscriber") return "abonné";
  if (plan === "lifetime") return "à vie";
  if (plan === "free") return "gratuit";
  const days = Math.max(1, Math.ceil((Date.parse(trial_ends_at) - now) / DAY));
  return `essai, ${days} jour${days > 1 ? "s" : ""}`;
}

/** Where an invitation stands, and the tone of its tag. */
export function invitationState({ accepted_at, used_at, expires_at }: Invitation, now = Date.now()): { label: string; tone: "lime" | "sun" | "" } {
  if (used_at) return { label: `utilisée le ${shortDay.format(new Date(used_at))}`, tone: "lime" };
  if (Date.parse(expires_at) <= now) return { label: "expirée", tone: "" };
  if (accepted_at) return { label: "adresse donnée", tone: "sun" };
  return { label: "pas encore ouverte", tone: "sun" };
}

const longDay = new Intl.DateTimeFormat("fr-FR", { timeZone: ZONE, day: "numeric", month: "long" });

/** « 17 janvier ». */
export const longDate = (instant: string) => longDay.format(new Date(instant));

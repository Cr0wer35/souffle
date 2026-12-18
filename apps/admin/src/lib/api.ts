// The only file that calls the API. The session is a cookie that no script can read.

export type Kind = "bug" | "idea" | "love" | "dictation";
export type Plan = "subscriber" | "lifetime" | "trial" | "friend" | "free" | "blocked";

export interface Day {
  day: string;
  active_accounts: number;
}

export interface Stats {
  accounts_created: number;
  active_accounts: number;
  /** Of the accounts created in the period whose first seven days are over: those that dictated on 3 distinct days in them. */
  activation: { activated: number; eligible: number };
  /** Accounts created in the period, by answer to « Comment avez-vous connu Souffle ? »; `unsaid` for none. */
  sources: Record<string, number>;
  /** Contracts stopped, and purchases given back within 14 days, over the period, by reason; `unsaid` for none. */
  leaving: Record<"stop" | "withdraw", Record<string, number>>;
  /** Now, whatever the period: the confirmed addresses that will hear the day Souffle is on Windows. A count, never a list. */
  windows_waiting: number;
  budget_today: { spent_microdollars: number; limit_microdollars: number };
  estimated_cost_eur: number;
  cost_microdollars: number;
  /** Microdollars, over the period. */
  cost_by_access: Record<"trial" | "friend" | "free" | "paying", number>;
  /** Now, whatever the period. Amounts in cents, before Stripe's fees. */
  paying: { month: number; year: number; card_refused: number; lifetime: number; monthly_cents: number; lifetime_cents: number };
  days: (Day & { dictation_seconds: number })[];
}

export interface Feedback {
  id: string;
  kind: Kind;
  /** Of a dictation, what should have been written; may be empty. */
  message: string;
  /** Of a dictation, until it is settled. */
  heard: string | null;
  written: string | null;
  app_version: string;
  os_version: string;
  /** The account's, or the one given without an account; null when none was given. */
  email: string | null;
  /** Null without an account: not signed in yet, or an older app used with own keys. */
  plan: Plan | null;
  trial_ends_at: string | null;
  created_at: string;
  settled_at: string | null;
  /** Our answers by e-mail, the oldest first. */
  replies: Reply[];
}

export interface Reply {
  id: string;
  body: string;
  sent_at: string;
}

export interface People {
  total: number;
  people: Person[];
}

export interface Person {
  email: string;
  plan: Plan;
  trial_ends_at: string;
  free_until: string | null;
  last_used_at: string | null;
  dictations: number;
  estimated_cost_eur: number;
}

/** A friend's link: made here, given on the site, used at the first sign-in. The link itself is never read back. */
export interface Invitation {
  id: string;
  for_whom: string;
  created_at: string;
  /** To give an address, or once given, to sign in. */
  expires_at: string;
  accepted_at: string | null;
  used_at: string | null;
}

export interface MadeLink {
  link: string;
  expires_at: string;
}

export interface Performance {
  median_ms: number | null;
  slowest_ms: number | null;
  calls: number;
  failed: number;
  failures: { code: string; count: number }[];
  days: { day: string; median_ms: number | null }[];
  versions: { version: string; macs: number }[];
}

export interface Inbox {
  waiting: number;
  feedback: Feedback[];
}

/** A refusal of the API, by its stable code; `unreachable` when there was no answer to read. */
export class Refusal extends Error {
  constructor(readonly code: string) {
    super(code);
  }
}

export const SIGN_IN = "/connexion";

async function call(method: "GET" | "POST" | "DELETE", path: string, body?: object): Promise<Response> {
  const request: RequestInit = { method, credentials: "same-origin", cache: "no-store" };
  if (body) Object.assign(request, { body: JSON.stringify(body), headers: { "Content-Type": "application/json" } });
  const answer = await fetch(`/v1/admin/${path}`, request).catch(() => undefined);
  if (answer?.ok) return answer;
  const code: unknown = (await answer?.json().catch(() => undefined))?.code;
  throw new Refusal(typeof code === "string" ? code : "unreachable");
}

/** Once the session is over, or the address off the list: back to the door. */
async function inside(method: "GET" | "POST", path: string, body?: object): Promise<Response> {
  try {
    return await call(method, path, body);
  } catch (error) {
    if (error instanceof Refusal && ["signed_out", "forbidden"].includes(error.code)) location.assign(SIGN_IN);
    throw error;
  }
}

export async function askCode(email: string): Promise<string> {
  const answer = await call("POST", "link", { email });
  return ((await answer.json()) as { request_id: string }).request_id;
}

export async function enter(requestId: string, code: string): Promise<void> {
  await call("POST", "session", { request_id: requestId, code });
}

export async function leave(): Promise<void> {
  await call("DELETE", "session").catch(() => undefined);
  location.assign(SIGN_IN);
}

export async function readStats(from: string, to: string): Promise<Stats> {
  return (await inside("GET", `stats?${new URLSearchParams({ from, to })}`)).json() as Promise<Stats>;
}

export async function readPeople(): Promise<People> {
  return (await inside("GET", "people")).json() as Promise<People>;
}

export async function readPerformance(from: string, to: string): Promise<Performance> {
  return (await inside("GET", `performance?${new URLSearchParams({ from, to })}`)).json() as Promise<Performance>;
}

export async function readInbox(): Promise<Inbox> {
  return (await inside("GET", "feedback")).json() as Promise<Inbox>;
}

export async function settle(id: string): Promise<void> {
  await inside("POST", `feedback/${encodeURIComponent(id)}/settle`);
}

/** Sent by e-mail to the person, then kept with the feedback; `no_address` without an account. */
export async function reply(id: string, body: string): Promise<Reply> {
  return (await inside("POST", `feedback/${encodeURIComponent(id)}/reply`, { body })).json() as Promise<Reply>;
}

export async function readInvitations(): Promise<Invitation[]> {
  return (await inside("GET", "invitations")).json() as Promise<Invitation[]>;
}

/** The link is in this answer only: the API keeps its digest. */
export async function invite(forWhom: string): Promise<MadeLink> {
  return (await inside("POST", "invitations", { for_whom: forWhom })).json() as Promise<MadeLink>;
}

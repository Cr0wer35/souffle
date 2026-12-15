// « Retours »: what people wrote, one at a time. What they wrote is React text, never HTML.
import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent } from "react";

import { Office } from "@/components/office/Office";
import { Choice, Nothing, Tag } from "@/components/office/pieces";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";
import { readInbox, Refusal, reply, settle, type Feedback, type Reply } from "@/lib/api";
import { useReading } from "@/lib/reading";
import { cn } from "@/lib/utils";
import { account, KINDS, moment, when } from "@/lib/words";

const ERASED = "Textes effacés.";

/** Why an answer did not leave; the text stays in the box. */
const NOT_SENT: Record<string, string> = {
  upstream_unavailable: "L’e-mail n’est pas parti. Réessayez dans un instant.",
  rate_limited: "Plus d’e-mail possible aujourd’hui. Réessayez demain.",
  invalid_request: "La réponse est vide ou trop longue (5\u00a0000\u00a0caractères au plus).",
  no_address: "Pas d’adresse pour répondre.",
};

type Shown = "waiting" | "settled" | "all";

const EMPTY: Record<Shown, string> = {
  waiting: "Rien à lire.",
  settled: "Aucun retour réglé pour l’instant.",
  all: "Aucun retour pour l’instant.",
};

export default function Inbox() {
  const reading = useReading(readInbox);
  const [received, setReceived] = useState<Feedback[]>([]);
  const [waiting, setWaiting] = useState(0);
  const [shown, setShown] = useState<Shown>("waiting");
  const [openId, setOpenId] = useState<string>();

  useEffect(() => {
    if (reading.state !== "ready") return;
    setReceived(reading.data.feedback);
    setWaiting(reading.data.waiting);
    const linked = reading.data.feedback.find((one) => `#${one.id}` === location.hash);
    if (linked) setOpenId(linked.id);
    if (linked?.settled_at) setShown("all");
  }, [reading.state, reading.data]);

  const listed = received.filter((one) => shown === "all" || (shown === "waiting") === !one.settled_at);
  const open = listed.find((one) => one.id === openId) ?? listed[0];
  const loaded = reading.state === "ready" || reading.data !== undefined;

  /** Settled here: its texts are gone at once, as on the server. */
  function settled(one: Feedback): void {
    setReceived((all) => all.map((other) => (other.id === one.id ? { ...other, settled_at: new Date().toISOString(), heard: null, written: null } : other)));
    setWaiting((count) => count - 1);
  }

  function replied(one: Feedback, sent: Reply): void {
    setReceived((all) => all.map((other) => (other.id === one.id ? { ...other, replies: [...other.replies, sent] } : other)));
  }

  const options = [
    { value: "waiting", label: waiting ? `À lire, ${waiting}` : "À lire" },
    { value: "settled", label: "Réglés" },
    { value: "all", label: "Tout" },
  ] as const;

  return (
    <Office title="Retours" here="feedback" waiting={loaded ? waiting : undefined} state={reading.state} onRetry={reading.retry} beside={<Choice label="Lesquels" options={options} chosen={shown} onChoose={setShown} />}>
      {!loaded ? (
        <Waiting />
      ) : listed.length === 0 ? (
        <Nothing className="min-h-[360px] rounded-xl border border-solid border-border" title={EMPTY[shown]}>
          {shown === "waiting" ? "Chaque retour envoyé depuis l’app arrive ici." : undefined}
        </Nothing>
      ) : (
        <Card className="grid min-h-[520px] gap-0 overflow-hidden rounded-xl border border-border py-0 shadow-none ring-0 @min-[900px]/inset:grid-cols-[minmax(280px,340px)_minmax(0,1fr)]">
          <List listed={listed} open={open} onOpen={(one) => setOpenId(one.id)} />
          {open && <Reader key={open.id} one={open} onSettled={settled} onReplied={replied} />}
        </Card>
      )}
    </Office>
  );
}

function List({ listed, open, onOpen }: { listed: Feedback[]; open: Feedback | undefined; onOpen: (one: Feedback) => void }) {
  const list = useRef<HTMLUListElement>(null);

  // Les flèches passent d'un retour à l'autre, comme dans une boîte de réception.
  function onKey(event: KeyboardEvent<HTMLUListElement>): void {
    const step = { ArrowDown: 1, ArrowUp: -1, Home: -Infinity, End: Infinity }[event.key];
    if (step === undefined || !open) return;
    event.preventDefault();
    const index = Math.min(listed.length - 1, Math.max(0, listed.indexOf(open) + step));
    onOpen(listed[index]!);
    list.current?.querySelectorAll("button")[index]?.focus();
  }

  return (
    <ul ref={list} onKeyDown={onKey} aria-label="Retours" className="grid max-h-[70vh] content-start gap-1 overflow-y-auto border-b p-2 @min-[900px]/inset:max-h-none @min-[900px]/inset:border-r @min-[900px]/inset:border-b-0">
      {listed.map((one) => {
        const current = one === open;
        return (
          <li key={one.id}>
            <button
              type="button"
              aria-current={current ? "true" : undefined}
              tabIndex={current ? 0 : -1}
              onClick={(event) => {
                onOpen(one);
                // Sur un écran étroit, le message est sous la liste : on y descend.
                const card = event.currentTarget.closest("[data-slot=card]");
                const listed = event.currentTarget.closest("ul");
                requestAnimationFrame(() => {
                  const reader = card?.querySelector("article");
                  if (reader && listed && reader.getBoundingClientRect().top >= listed.getBoundingClientRect().bottom - 1) reader.scrollIntoView({ behavior: "smooth" });
                });
              }}
              className={cn(
                "grid w-full gap-1.5 rounded-[12px] px-3.5 py-3 text-left transition-colors focus-visible:ring-2 focus-visible:ring-lime-600 focus-visible:outline-none",
                current ? "bg-surface" : "hover:bg-surface/60",
              )}
            >
              <span className="flex items-center justify-between gap-3">
                <Tag tone={KINDS[one.kind].tone}>{KINDS[one.kind].label}</Tag>
                <time className="text-[12px] whitespace-nowrap text-muted-foreground tabular-nums">{when(one.created_at)}</time>
              </span>
              <span className={cn("line-clamp-2 text-[14px] leading-5 break-words", current ? "text-ink" : "text-ink/85")}>
                {one.kind === "dictation" ? (one.written ?? ERASED) : one.message}
              </span>
            </button>
          </li>
        );
      })}
    </ul>
  );
}

function Reader({ one, onSettled, onReplied }: { one: Feedback; onSettled: (one: Feedback) => void; onReplied: (one: Feedback, sent: Reply) => void }) {
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState(false);
  const [draft, setDraft] = useState("");
  const [sending, setSending] = useState(false);
  const [notSent, setNotSent] = useState<string>();
  const { kind, message, heard, written, email, app_version, os_version, created_at, settled_at, replies } = one;
  const isDictation = kind === "dictation";

  async function onSettle(): Promise<void> {
    setBusy(true);
    setProblem(false);
    try {
      await settle(one.id);
      onSettled(one);
    } catch {
      setProblem(true);
    }
    setBusy(false);
  }

  async function onSend(event?: FormEvent): Promise<void> {
    event?.preventDefault();
    if (sending || !draft.trim()) return;
    setSending(true);
    setNotSent(undefined);
    try {
      onReplied(one, await reply(one.id, draft));
      setDraft("");
    } catch (error) {
      setNotSent(NOT_SENT[error instanceof Refusal ? error.code : ""] ?? "Ce n’est pas envoyé. Réessayez.");
    }
    setSending(false);
  }

  /** ⌘↩ envoie, comme dans Mail. */
  function onKey(event: KeyboardEvent<HTMLTextAreaElement>): void {
    if (event.key !== "Enter" || !(event.metaKey || event.ctrlKey)) return;
    event.preventDefault();
    void onSend();
  }

  const facts = [
    ["De", email ?? "Sans adresse"],
    ["Reçu", when(created_at)],
    ["Souffle", app_version],
    ["macOS", os_version],
    ["Compte", one.plan && one.trial_ends_at ? account({ plan: one.plan, trial_ends_at: one.trial_ends_at }) : "sans compte"],
  ];

  return (
    <article className="min-w-0 px-5 py-6 @min-[640px]/inset:px-8 @min-[640px]/inset:py-8">
      <Tag tone={KINDS[kind].tone}>{KINDS[kind].label}</Tag>
      {!(isDictation && written !== null) && (
        <p className="mt-4 max-w-[34em] font-heading text-[21px] leading-[1.35] font-semibold tracking-[-0.015em] break-words whitespace-pre-wrap @min-[640px]/inset:text-[24px]">{isDictation ? ERASED : message}</p>
      )}
      {written !== null && (
        <div className="mt-5 max-w-[34em]">
          <dl className="grid gap-4">
            {[
              ["La personne a dit", heard ?? "Plus gardé sur son Mac."],
              ["Souffle a écrit", written],
              ["Il fallait écrire", message || "Rien de précisé."],
            ].map(([term, text]) => (
              <div key={term} className="rounded-[12px] bg-surface px-4 py-3">
                <dt className="text-[12px] font-medium text-muted-foreground">{term}</dt>
                <dd className="mt-1 text-[16px] leading-[1.45] break-words whitespace-pre-wrap">{text}</dd>
              </div>
            ))}
          </dl>
          <p className="mt-3 text-[13px] leading-5 text-muted-foreground">Ces textes s’effacent dès que c’est réglé, au plus tard 30&nbsp;jours après l’envoi.</p>
        </div>
      )}
      <dl className="mt-7 grid grid-cols-2 gap-x-8 gap-y-4 border-t pt-6 text-[13px] @min-[1200px]/inset:grid-cols-[minmax(0,2fr)_repeat(4,minmax(0,1fr))] [&>div:first-child]:col-span-2 @min-[1200px]/inset:[&>div:first-child]:col-span-1">
        {facts.map(([term, value]) => (
          <div key={term} className="min-w-0">
            <dt className="text-muted-foreground">{term}</dt>
            <dd className="mt-0.5 truncate font-medium tabular-nums" title={value ?? undefined}>
              {value}
            </dd>
          </div>
        ))}
      </dl>
      {replies.length > 0 && (
        <ol aria-label="Vos réponses" className="mt-7 grid max-w-[34em] gap-3">
          {replies.map((sent) => (
            <li key={sent.id} className="rounded-[12px] bg-surface px-4 py-3">
              <p className="text-[12px] font-medium text-muted-foreground">Vous avez répondu, {moment(sent.sent_at)}</p>
              <p className="mt-1 text-[16px] leading-[1.45] break-words whitespace-pre-wrap">{sent.body}</p>
            </li>
          ))}
        </ol>
      )}
      <form onSubmit={(event) => void onSend(event)} className="mt-7 max-w-[34em]">
        {email ? (
          <>
            <label htmlFor="reply" className="text-[13px] text-muted-foreground">
              Votre réponse
            </label>
            <Textarea
              id="reply"
              value={draft}
              onChange={(event) => setDraft(event.target.value)}
              onKeyDown={onKey}
              maxLength={5000}
              aria-keyshortcuts="Meta+Enter"
              aria-invalid={notSent ? true : undefined}
              aria-describedby={notSent ? "not-sent" : undefined}
              className="mt-1.5 max-h-[50vh] min-h-28 rounded-[12px] px-4 py-3 text-[16px] leading-[1.45] shadow-none focus-visible:border-lime-600 focus-visible:ring-3 focus-visible:ring-lime-600/25 aria-invalid:border-red-text aria-invalid:ring-red-text/15 md:text-[16px]"
            />
            {notSent && (
              <p id="not-sent" role="alert" className="mt-2 text-[13px] text-red-text">
                {notSent}
              </p>
            )}
          </>
        ) : (
          <p className="text-[13px] text-muted-foreground">Sans compte&nbsp;: pas d’adresse pour répondre.</p>
        )}
        <div className="mt-4 flex flex-wrap items-center gap-2.5">
          <Button type="button" onClick={() => void onSettle()} disabled={settled_at !== null || busy} className="h-10 rounded-[12px] px-5 font-semibold">
            {settled_at ? "Réglé" : "C’est réglé"}
          </Button>
          {email && (
            <>
              <Button type="submit" variant="secondary" disabled={sending || !draft.trim()} className="h-10 rounded-[12px] px-5 font-semibold">
                {sending ? "Envoi…" : "Envoyer"}
              </Button>
              <kbd className="hidden font-sans text-[12px] text-muted-foreground @min-[640px]/inset:inline">⌘↩</kbd>
            </>
          )}
        </div>
      </form>
      {problem && (
        <p role="alert" className="mt-3 text-[13px] text-red-text">
          Ce n’est pas enregistré. Réessayez.
        </p>
      )}
    </article>
  );
}

function Waiting() {
  return (
    <Card className="grid min-h-[520px] gap-0 overflow-hidden rounded-xl border border-border py-0 shadow-none ring-0 @min-[900px]/inset:grid-cols-[minmax(280px,340px)_minmax(0,1fr)]">
      <div className="grid content-start gap-1 border-b p-2 @min-[900px]/inset:border-r @min-[900px]/inset:border-b-0">
        {[0, 1, 2, 3].map((index) => (
          <div key={index} className="grid h-[76px] content-center gap-2 px-3.5">
            <Skeleton className="h-6 w-28 rounded-full" />
            <Skeleton className="h-3.5 w-11/12" />
          </div>
        ))}
      </div>
      <div className="px-5 py-6 @min-[640px]/inset:px-8 @min-[640px]/inset:py-8">
        <Skeleton className="h-6 w-28 rounded-full" />
        <Skeleton className="mt-5 h-6 w-3/4" />
        <Skeleton className="mt-3 h-6 w-1/2" />
      </div>
    </Card>
  );
}

// « Inviter »: a friend's first name, the link shown once to copy and send, then where each invitation stands.
import { useState, type SubmitEvent } from "react";

import { Nothing, Panel, Tag } from "@/components/office/pieces";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import { invite, readInvitations, type MadeLink } from "@/lib/api";
import { useReading } from "@/lib/reading";
import { invitationState, longDate } from "@/lib/words";

export function Invitations() {
  const [made, setMade] = useState(0);
  const reading = useReading(readInvitations, String(made));
  const invitations = reading.data;

  return (
    <Panel title="Inviter un ami" aside="Trois mois offerts, à sa première connexion">
      <Invite onMade={() => setMade((count) => count + 1)} />
      <ul className="mt-5 divide-y border-t">
        {reading.state === "failed" && <li className="py-3 text-[14px] text-muted-foreground">Impossible de lire les invitations.</li>}
        {!invitations && reading.state !== "failed" && <li className="py-3"><Skeleton className="h-3.5 w-48" /></li>}
        {invitations?.length === 0 && <li><Nothing quiet title="Aucune invitation pour l’instant." /></li>}
        {invitations?.map((invitation) => {
          const state = invitationState(invitation);
          return (
            <li key={invitation.id} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 py-3 text-[14px]">
              <span className="font-semibold">{invitation.for_whom}</span>
              <span className="flex items-center gap-3 text-muted-foreground">
                faite le {longDate(invitation.created_at)}
                <Tag tone={state.tone}>{state.label}</Tag>
              </span>
            </li>
          );
        })}
      </ul>
    </Panel>
  );
}

function Invite({ onMade }: { onMade: () => void }) {
  const [name, setName] = useState("");
  const [sending, setSending] = useState(false);
  const [failed, setFailed] = useState(false);
  const [link, setLink] = useState<MadeLink>();
  const [copied, setCopied] = useState(false);

  async function make(event: SubmitEvent) {
    event.preventDefault();
    setSending(true);
    setFailed(false);
    try {
      setLink(await invite(name.trim()));
      setName("");
      setCopied(false);
      onMade();
    } catch {
      setFailed(true);
    } finally {
      setSending(false);
    }
  }

  async function copy(text: string) {
    await navigator.clipboard.writeText(text).then(() => setCopied(true), () => undefined);
  }

  return (
    <div className="grid gap-4">
      <form onSubmit={(event) => void make(event)} className="flex flex-wrap gap-3">
        <Input
          value={name}
          onChange={(event) => setName(event.target.value)}
          placeholder="Son prénom"
          aria-label="Prénom de l’ami"
          maxLength={100}
          required
          autoComplete="off"
          className="h-10 min-w-0 flex-1 basis-48 rounded-[12px] border-transparent bg-surface text-[14px] shadow-none focus-visible:bg-white focus-visible:ring-2 focus-visible:ring-lime-600"
        />
        <Button type="submit" disabled={sending || !name.trim()} className="h-10 rounded-[12px] px-4">
          Créer le lien
        </Button>
      </form>
      {failed && <p className="text-[13px] text-destructive">Le lien n’a pas pu être créé. Réessayez.</p>}
      {link && (
        <div className="grid gap-2 rounded-xl bg-lime-100 p-4 text-lime-950">
          <div className="flex flex-wrap items-center gap-3">
            <code className="min-w-0 flex-1 truncate text-[13px]" title={link.link}>{link.link}</code>
            <Button type="button" size="sm" onClick={() => void copy(link.link)} className="rounded-[10px]">
              {copied ? "Copié" : "Copier"}
            </Button>
          </div>
          <p className="text-[13px] leading-5">
            Ce lien ne s’affiche qu’une fois. Envoyez-le à votre ami&nbsp;: il est valable jusqu’au {longDate(link.expires_at)}.
          </p>
        </div>
      )}
    </div>
  );
}

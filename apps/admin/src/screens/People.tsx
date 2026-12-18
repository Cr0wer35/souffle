// « Personnes »: who uses Souffle, when and how much, and the friends invited. Never what they dictate.
import { useState } from "react";

import { LineIcon } from "@/components/office/LineIcon";
import { Office } from "@/components/office/Office";
import { Hold, Nothing, Panel, Tag } from "@/components/office/pieces";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { readPeople, type Person } from "@/lib/api";
import { useReading } from "@/lib/reading";
import { account, count, euros, people as named, PLAN_TONES, when } from "@/lib/words";
import { InviteButton } from "./people/Invitations";

export default function People() {
  const reading = useReading(readPeople);
  const [asked, setAsked] = useState("");
  const everyone = reading.data?.people;
  const total = reading.data?.total ?? 0;
  const found = everyone?.filter(({ email }) => email.toLowerCase().includes(asked.trim().toLowerCase()));
  const among = everyone && total > everyone.length ? ` Les ${count(everyone.length)} dernières à s’en être servi sont ici.` : "";

  return (
    <Office title="Personnes" here="people" state={reading.state} onRetry={reading.retry} beside={<Beside asked={asked} onAsk={setAsked} />}>
      <Panel className="p-0 @min-[640px]/inset:p-0">
        <div role="region" aria-label="Personnes" tabIndex={0} className="overflow-x-auto rounded-xl focus-visible:ring-2 focus-visible:ring-lime-600 focus-visible:outline-none">
          <Table className="table-fixed text-[14px]">
            <TableHeader className="[&_tr]:border-b">
              <TableRow className="hover:bg-transparent">
                <TableHead className="h-12 w-auto pl-6 font-medium text-muted-foreground">Adresse</TableHead>
                <TableHead className="hidden h-12 w-[200px] font-medium text-muted-foreground @min-[600px]/inset:table-cell">Compte</TableHead>
                <TableHead className="hidden @min-[880px]/inset:table-cell h-12 w-[136px] font-medium text-muted-foreground">Dernière fois</TableHead>
                <TableHead className="hidden @min-[600px]/inset:table-cell h-12 w-[150px] text-right font-medium text-muted-foreground">Dictées, 30&nbsp;jours</TableHead>
                <TableHead className="h-12 w-[124px] pr-6 text-right font-medium text-muted-foreground">Coût, 30&nbsp;jours</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>{found ? found.map((person) => <Row key={person.email} person={person} />) : <Waiting />}</TableBody>
          </Table>
          {found && found.length === 0 && (
            <div className="border-t">
              {everyone?.length ? (
                <Nothing className="min-h-[200px]" title="Personne à cette adresse." />
              ) : (
                <Nothing className="min-h-[260px]" title="Personne n’a encore de compte.">
                  Chaque personne qui crée un compte apparaîtra ici.
                </Nothing>
              )}
            </div>
          )}
        </div>
      </Panel>
      <p className="mt-4 text-[13px] leading-5 text-pretty text-muted-foreground">
        {reading.data ? `${named(total)}.${among}` : <Hold className="h-3 w-24" />} Jamais ce que les gens dictent&nbsp;: seulement quand, et combien.
      </p>
    </Office>
  );
}

/** The search, and « Inviter » beside it. */
function Beside({ asked, onAsk }: { asked: string; onAsk: (value: string) => void }) {
  return (
    <div className="flex gap-2">
      <Search value={asked} onChange={onAsk} />
      <InviteButton />
    </div>
  );
}

function Search({ value, onChange }: { value: string; onChange: (value: string) => void }) {
  return (
    <label className="relative block w-full @min-[640px]/inset:w-[280px]">
      <LineIcon name="search" className="pointer-events-none absolute top-1/2 left-3.5 size-[18px] -translate-y-1/2 text-muted-foreground" />
      <Input
        type="search"
        value={value}
        onChange={(event) => onChange(event.target.value)}
        placeholder="Chercher une adresse"
        aria-label="Chercher une adresse"
        autoComplete="off"
        className="h-10 rounded-[12px] border-transparent bg-surface pl-10 text-[14px] shadow-none placeholder:text-muted-foreground focus-visible:border-transparent focus-visible:bg-white focus-visible:ring-2 focus-visible:ring-lime-600"
      />
    </label>
  );
}

function Row({ person }: { person: Person }) {
  return (
    <TableRow className="h-[52px] hover:bg-surface/60 [&>td]:py-3">
      <TableCell className="pl-6">
        <span className="block truncate font-semibold" title={person.email}>
          {person.email}
        </span>
        <span className="mt-1.5 block @min-[600px]/inset:hidden">
          <Tag tone={PLAN_TONES[person.plan]}>{account(person)}</Tag>
        </span>
      </TableCell>
      <TableCell className="hidden @min-[600px]/inset:table-cell">
        <Tag tone={PLAN_TONES[person.plan]}>{account(person)}</Tag>
      </TableCell>
      <TableCell className="hidden @min-[880px]/inset:table-cell text-muted-foreground">{person.last_used_at ? when(person.last_used_at) : "jamais"}</TableCell>
      <TableCell className="hidden @min-[600px]/inset:table-cell text-right tabular-nums">{count(person.dictations)}</TableCell>
      <TableCell className="pr-6 text-right tabular-nums">{euros(person.estimated_cost_eur)}</TableCell>
    </TableRow>
  );
}

/** Eight lines of the height of a person, while the list comes. */
function Waiting() {
  return Array.from({ length: 8 }, (_, index) => (
    <TableRow key={index} className="h-[52px] hover:bg-transparent">
      <TableCell className="pl-6">
        <Skeleton className="h-3.5 w-full max-w-52" />
      </TableCell>
      <TableCell className="hidden @min-[600px]/inset:table-cell">
        <Skeleton className="h-6 w-20 rounded-full" />
      </TableCell>
      <TableCell className="hidden @min-[880px]/inset:table-cell">
        <Skeleton className="h-3.5 w-16" />
      </TableCell>
      <TableCell className="hidden @min-[600px]/inset:table-cell">
        <Skeleton className="ml-auto h-3.5 w-10" />
      </TableCell>
      <TableCell className="pr-6">
        <Skeleton className="ml-auto h-3.5 w-14" />
      </TableCell>
    </TableRow>
  ));
}

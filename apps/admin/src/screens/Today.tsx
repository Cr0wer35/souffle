// « Aujourd’hui »: who dictates, who started, where they came from, why they leave, what it costs, what waits for an answer.
import { useState } from "react";
import { Bar, BarChart, CartesianGrid, Rectangle, XAxis, YAxis, type BarShapeProps } from "recharts";

import { Office } from "@/components/office/Office";
import { EmptyChart, Hold, Nothing, Panel, Period, Said, Tag, Tile, type Days } from "@/components/office/pieces";
import { ChartContainer, ChartTooltip, type ChartConfig } from "@/components/ui/chart";
import { Progress } from "@/components/ui/progress";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { readInbox, readStats, type Feedback, type Stats } from "@/lib/api";
import { useReading } from "@/lib/reading";
import { cn } from "@/lib/utils";
import { count, dayName, euros, KINDS, lastDays, length, money, people, percent, REASONS, SOURCES, when } from "@/lib/words";

const COSTS = [["trial", "À l’essai"], ["free", "Formule gratuite"], ["friend", "Comptes offerts"], ["paying", "Clients"]] as const;
const CHART: ChartConfig = { people: { label: "Personnes" } };
/** The chart and what replaces it have this height: nothing moves when the numbers come. */
const CHART_HEIGHT = "min-h-[248px] flex-1";

export default function Today() {
  const [days, setDays] = useState<Days>("30");
  const reading = useReading(async () => {
    const { from, to } = lastDays(Number(days));
    const [stats, inbox] = await Promise.all([readStats(from, to), readInbox()]);
    return { days: Number(days), stats, inbox };
  }, days);
  const { stats, inbox } = reading.data ?? {};
  const waiting = reading.state === "loading";
  const over = `sur ${reading.data?.days ?? days} jours`;

  return (
    <Office title="Aujourd’hui" here="today" waiting={inbox?.waiting} state={reading.state} onRetry={reading.retry} beside={<Period chosen={days} onChoose={setDays} />}>
      <Tiles stats={stats} over={over} waiting={waiting} />
      <div className="mt-4 grid gap-4 @min-[1000px]/inset:grid-cols-[minmax(0,1.55fr)_minmax(0,1fr)]">
        <Panel className="flex flex-col" title="Personnes qui dictent, par jour" aside={stats ? `${people(stats.active_accounts)} ${over}` : <Hold className="h-3 w-36" />}>
          <Columns stats={stats} waiting={waiting} />
        </Panel>
        <Panel title="Retours à lire" aside={<a href="/retours" className="rounded-sm font-semibold text-lime-700 underline-offset-4 hover:text-lime-800 hover:underline">Tout voir</a>} className="flex flex-col">
          <Lines feedback={inbox?.feedback.filter((one) => !one.settled_at).slice(0, 3)} />
          <Budget budget={stats?.budget_today} />
        </Panel>
      </div>
      <div className="mt-4 grid gap-4 @min-[720px]/inset:grid-cols-2">
        <Panel title="Ça rentre" aside="avant les frais de Stripe">
          <Paying paying={stats?.paying} />
        </Panel>
        <Panel title="Ce que coûte chacun" aside="sur la période">
          <Costs stats={stats} />
        </Panel>
        <Panel title="D’où ils viennent" aside="comptes créés sur la période" className="flex flex-col">
          <Answers labels={SOURCES} counts={stats?.sources} noun="comptes" none="Aucun compte créé sur la période." />
          {/* Today, whatever the period: who confirmed they want an e-mail the day Souffle is on Windows. */}
          <Foot label="Attendent Windows" value={stats && people(stats.windows_waiting)} />
        </Panel>
        <Panel title="Pourquoi ils partent" aside="résiliations sur la période" className="flex flex-col">
          <Leaving leaving={stats?.leaving} />
        </Panel>
      </div>
    </Office>
  );
}

function Tiles({ stats, over, waiting }: { stats: Stats | undefined; over: string; waiting: boolean }) {
  const [today, yesterday] = [stats?.days.at(-1), stats?.days.at(-2)];
  const [time, unit] = stats ? length(stats.days.reduce((sum, day) => sum + day.dictation_seconds, 0)) : [0, ""];
  const each = stats && stats.estimated_cost_eur / Math.max(1, stats.active_accounts);
  const activation = stats?.activation;
  return (
    <div className="grid gap-4 @min-[480px]/inset:grid-cols-2 @min-[1100px]/inset:grid-cols-5">
      <Tile main className="@min-[480px]/inset:col-span-2 @min-[1100px]/inset:col-span-1" label="Ont dicté aujourd’hui" waiting={waiting} figure={today && { value: today.active_accounts }} note={yesterday && `hier : ${count(yesterday.active_accounts)}`} />
      <Tile label="Nouveaux comptes" waiting={waiting} figure={stats && { value: stats.accounts_created }} note={stats && over} />
      <Tile label="Temps dicté" waiting={waiting} figure={stats && { value: time }} unit={unit} note={stats && over} />
      {/* 3 jours de dictée dans leurs 7 premiers (jours de Paris), parmi les comptes de la période qui les ont finis. */}
      <Tile
        label="Activés"
        waiting={waiting}
        figure={activation && (activation.eligible ? { value: activation.activated } : { word: "–" })}
        unit={activation?.eligible ? `sur ${count(activation.eligible)}` : undefined}
        note={activation && (activation.eligible ? `${percent(activation.activated, activation.eligible)} · 3 jours sur 7` : "Aucun n’a fini ses 7 jours")}
      />
      <Tile label="Ça nous coûte" waiting={waiting} figure={stats && { value: stats.estimated_cost_eur, decimals: 2 }} unit="€" note={each === undefined ? undefined : `${euros(each)} par personne`} />
    </div>
  );
}

function Columns({ stats, waiting }: { stats: Stats | undefined; waiting: boolean }) {
  if (!stats) return <Skeleton className={cn(CHART_HEIGHT, "w-full rounded-[14px]")} />;
  if (stats.days.every((day) => day.active_accounts === 0)) {
    return (
      <EmptyChart className={CHART_HEIGHT} title={`Personne n’a dicté ces ${stats.days.length} derniers jours.`}>
        Une colonne par jour apparaîtra ici dès la première dictée.
      </EmptyChart>
    );
  }
  const data = stats.days.map((day) => ({ day: day.day, people: day.active_accounts }));
  const most = Math.max(...data.map((day) => day.people));
  return (
    <ChartContainer
      config={CHART}
      className={cn(CHART_HEIGHT, "aspect-auto w-full transition-opacity", waiting && "opacity-40")}
      role="img"
      aria-label={`Personnes par jour, ${data.length} jours. Le plus haut : ${people(most)}.`}
    >
      <BarChart data={data} margin={{ top: 8, right: 16, bottom: 0, left: 0 }} barCategoryGap={data.length > 40 ? 1 : "18%"} accessibilityLayer>
        <CartesianGrid vertical={false} stroke="var(--border)" />
        <XAxis dataKey="day" tickLine={false} axisLine={false} tickMargin={10} minTickGap={24} interval="preserveEnd" tickFormatter={dayName} />
        <YAxis width={36} tickLine={false} axisLine={false} allowDecimals={false} tickMargin={6} tickFormatter={count} tickCount={5} domain={[0, "auto"]} />
        <ChartTooltip cursor={{ fill: "var(--surface)" }} content={<Said say={(value) => people(value)} />} />
        <Bar
          dataKey="people"
          radius={[4, 4, 0, 0]}
          maxBarSize={22}
          shape={(bar: BarShapeProps) => <Rectangle {...bar} fill={bar.index === data.length - 1 ? "var(--color-today)" : "var(--color-people)"} />}
          activeBar={{ fill: "var(--lime-400)" }}
        />
      </BarChart>
    </ChartContainer>
  );
}

function Lines({ feedback }: { feedback: Feedback[] | undefined }) {
  if (!feedback) {
    return (
      <div className="-mx-2 grid gap-1">
        {[0, 1, 2].map((index) => (
          <div key={index} className="grid h-[70px] content-center gap-2 px-2">
            <Skeleton className="h-5 w-24 rounded-full" />
            <Skeleton className="h-3.5 w-4/5" />
          </div>
        ))}
      </div>
    );
  }
  if (feedback.length === 0) return <Nothing quiet title="Rien à lire." />;
  return (
    <ul className="-mx-2 grid gap-1">
      {feedback.map((one) => (
        <li key={one.id}>
          <a href={`/retours#${one.id}`} className="grid gap-1.5 rounded-[12px] px-2 py-2.5 transition-colors hover:bg-surface focus-visible:bg-surface">
            <span className="flex items-center justify-between gap-3">
              <Tag tone={KINDS[one.kind].tone}>{KINDS[one.kind].label}</Tag>
              <time className="text-[12px] whitespace-nowrap text-muted-foreground tabular-nums">{when(one.created_at)}</time>
            </span>
            <span className="truncate text-ink" title={one.message}>
              {one.message}
            </span>
          </a>
        </li>
      ))}
    </ul>
  );
}

function Budget({ budget }: { budget: Stats["budget_today"] | undefined }) {
  const [spent, limit] = budget ? [budget.spent_microdollars / 1e6, budget.limit_microdollars / 1e6] : [0, 0];
  const share = budget ? Math.min(100, (spent / Math.max(limit, 0.01)) * 100) : 0;
  return (
    <div className="mt-auto pt-6">
      <Separator className="mb-5" />
      <div className="flex items-baseline justify-between gap-4">
        <h3 className="text-[15px] leading-6 font-semibold">Budget du jour</h3>
        <span className="text-[13px] font-semibold whitespace-nowrap tabular-nums">{budget ? `${money(spent)} $ sur ${count(limit)} $` : <Hold className="h-3 w-24" />}</span>
      </div>
      <Meter value={share} label="Budget du jour dépensé" className="mt-3" />
      <p className="mt-2.5 text-[13px] leading-5 text-muted-foreground">Au-delà, Souffle s’arrête pour les comptes qui ne paient pas.</p>
    </div>
  );
}

function Meter({ value, label, className }: { value: number; label: string; className?: string }) {
  return (
    <Progress value={value} aria-label={label} getAriaValueText={(_, share) => `${Math.round(share ?? 0)} %`} className={cn("[&_[data-slot=progress-indicator]]:rounded-full [&_[data-slot=progress-indicator]]:bg-lime-600 [&_[data-slot=progress-track]]:h-2.5 [&_[data-slot=progress-track]]:bg-lime-100", className)} />
  );
}

function Paying({ paying }: { paying: Stats["paying"] | undefined }) {
  const rows = paying && [
    ["Abonnés par mois", count(paying.month)],
    ["Abonnés par an", count(paying.year)],
    ["Dont cartes refusées", count(paying.card_refused)],
    ["Offres à vie", `${count(paying.lifetime)} sur 100`],
    ["Payé en une fois", euros(paying.lifetime_cents / 100)],
  ];
  return (
    <>
      <p className="mb-4 flex h-11 items-baseline gap-1.5 whitespace-nowrap">
        {paying ? (
          <>
            <span className="font-heading text-[36px] leading-11 font-bold tracking-[-0.02em] tabular-nums">{money(paying.monthly_cents / 100)}</span>
            <span className="text-[15px] text-muted-foreground">€ par mois</span>
          </>
        ) : (
          <Hold className="h-8 w-40 self-center" />
        )}
      </p>
      <dl className="text-[14px]">
        {(rows ?? [["Abonnés par mois"], ["Abonnés par an"], ["Dont cartes refusées"], ["Offres à vie"], ["Payé en une fois"]]).map(([term, value]) => (
          <div key={term} className="flex h-10 items-center justify-between gap-4 border-t">
            <dt className="text-muted-foreground">{term}</dt>
            <dd className="font-semibold tabular-nums">{value ?? <Hold className="h-3 w-12" />}</dd>
          </div>
        ))}
      </dl>
    </>
  );
}

/** In euros, at the rate the server used for the total. */
function Costs({ stats }: { stats: Stats | undefined }) {
  const all = Math.max(stats?.cost_microdollars ?? 0, 1);
  return (
    <ul className="grid gap-5">
      {COSTS.map(([access, label]) => {
        const cost = stats?.cost_by_access[access];
        return (
          <li key={access}>
            <p className="flex items-baseline justify-between gap-4">
              <span className="text-[14px]">{label}</span>
              <b className="font-semibold tabular-nums">{cost === undefined ? <Hold className="h-3 w-14" /> : euros((cost / all) * stats!.estimated_cost_eur)}</b>
            </p>
            <Meter value={cost === undefined ? 0 : (cost / all) * 100} label={`Part de « ${label} »`} className="mt-2.5" />
          </li>
        );
      })}
    </ul>
  );
}

/** At the foot of a panel, one number of its own. */
function Foot({ label, value }: { label: string; value: string | undefined }) {
  return (
    <div className="mt-auto pt-6">
      <Separator className="mb-4" />
      <p className="flex items-baseline justify-between gap-4 text-[14px]">
        <span>{label}</span>
        <b className="font-semibold whitespace-nowrap tabular-nums">{value ?? <Hold className="h-3 w-20" />}</b>
      </p>
    </div>
  );
}

/** Contracts stopped and purchases given back, together: the reasons are the same. */
function Leaving({ leaving }: { leaving: Stats["leaving"] | undefined }) {
  const all = leaving && Object.keys({ ...leaving.stop, ...leaving.withdraw }).map((code) => [code, (leaving.stop[code] ?? 0) + (leaving.withdraw[code] ?? 0)]);
  const givenBack = leaving && Object.values(leaving.withdraw).reduce((sum, one) => sum + one, 0);
  return (
    <>
      <Answers labels={REASONS} counts={all && Object.fromEntries(all)} noun="départs" none="Personne n’est parti sur la période." />
      <Foot label="Dont achats remboursés sous 14 jours" value={givenBack === undefined ? undefined : count(givenBack)} />
    </>
  );
}

/** By answer: those we know, « Non dit », then any code this page does not know yet. */
function Answers({ labels, counts, noun, none }: { labels: Record<string, string>; counts: Record<string, number> | undefined; noun: string; none: string }) {
  if (!counts) {
    return (
      <div className="grid gap-1.5">
        {Object.keys(labels).map((code) => (
          <Skeleton key={code} className="h-8 w-full rounded-[8px]" />
        ))}
      </div>
    );
  }
  const codes = [...Object.keys(labels), ...Object.keys(counts).filter((code) => !(code in labels))];
  const rows = codes.map((code) => ({ code, label: labels[code] ?? code, value: counts[code] ?? 0 }));
  const total = rows.reduce((sum, row) => sum + row.value, 0);
  if (total === 0) return <Nothing quiet title={none} />;
  // « Non dit » has no bar: the bars compare the answers among themselves.
  const most = Math.max(1, ...rows.filter((row) => row.code !== "unsaid").map((row) => row.value));
  return (
    <ul className="grid gap-1.5" aria-label={`${count(total)} ${noun}, par réponse`}>
      {rows.map((row) => (
        <li key={row.code} className="relative flex h-8 min-w-0 items-center justify-between gap-4 px-2.5 text-[14px]">
          {row.code !== "unsaid" && row.value > 0 && <span aria-hidden="true" className="absolute inset-y-0 left-0 rounded-[8px] bg-lime-100" style={{ width: `${(row.value / most) * 100}%` }} />}
          <span className={cn("relative min-w-0 truncate", row.code === "unsaid" && "text-muted-foreground")} title={row.label}>
            {row.label}
          </span>
          <span className="relative shrink-0 whitespace-nowrap tabular-nums">
            <b className="font-semibold">{count(row.value)}</b> <span className="text-muted-foreground">· {percent(row.value, total)}</span>
          </span>
        </li>
      ))}
    </ul>
  );
}

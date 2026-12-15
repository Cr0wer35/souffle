// « Performance »: how long people wait, what fails, which versions are out there.
import { useState } from "react";
import { CartesianGrid, Line, LineChart, XAxis, YAxis } from "recharts";

import { Office } from "@/components/office/Office";
import { EmptyChart, Nothing, Panel, Period, Said, Tile, type Days } from "@/components/office/pieces";
import { ChartContainer, ChartTooltip, type ChartConfig } from "@/components/ui/chart";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { readPerformance, type Performance as Answer } from "@/lib/api";
import { useReading } from "@/lib/reading";
import { cn } from "@/lib/utils";
import { count, dayName, failure, lastDays, seconds } from "@/lib/words";

const CHART: ChartConfig = { median: { label: "Mise au propre" } };
const CHART_HEIGHT = "min-h-[248px] flex-1";
/** In milliseconds: the first step that leaves at most four lines. */
const STEPS = [100, 200, 500, 1000, 2000, 5000, 10_000, 30_000];

export default function Performance() {
  const [days, setDays] = useState<Days>("30");
  const reading = useReading(() => {
    const { from, to } = lastDays(Number(days));
    return readPerformance(from, to);
  }, days);
  const answer = reading.data;
  const waiting = reading.state === "loading";
  const today = answer?.days.at(-1)?.median_ms;

  return (
    <Office title="Performance" here="performance" state={reading.state} onRetry={reading.retry} beside={<Period chosen={days} onChoose={setDays} />}>
      <div className="grid gap-4 @min-[720px]/inset:grid-cols-3">
        <Tile main label="Mise au propre" waiting={waiting} {...timed(answer, answer?.median_ms)} note={answer && "une sur deux va plus vite"} />
        <Tile label="Les plus lentes" waiting={waiting} {...timed(answer, answer?.slowest_ms)} note={answer && "5 sur 100 dépassent ce temps"} />
        <Tile
          label="Échecs"
          waiting={waiting}
          figure={answer && failedShare(answer)}
          unit="%"
          note={answer && `${count(answer.failed)} sur ${count(answer.calls)} demandes`}
        />
      </div>
      <div className="mt-4 grid gap-4 @min-[1000px]/inset:grid-cols-[minmax(0,1.55fr)_minmax(0,1fr)]">
        <Panel className="flex flex-col" title="Temps de mise au propre, par jour" aside={answer ? (today ? `aujourd’hui : ${seconds(today)} s` : `${answer.days.length} jours`) : <Skeleton className="h-3 w-28" />}>
          <Chart days={answer?.days} waiting={waiting} />
        </Panel>
        <Panel title="Ce qui a échoué" className="flex flex-col">
          <Failures failures={answer?.failures} />
          <Separator className="my-6" />
          <h2 className="mb-4 text-[15px] leading-6 font-semibold">Versions utilisées, en Mac</h2>
          <Versions versions={answer?.versions} />
        </Panel>
      </div>
    </Office>
  );
}

/** Out of a hundred, to a tenth, without « ,0 ». */
function failedShare({ failed, calls }: Answer) {
  const share = Math.round((failed / Math.max(calls, 1)) * 1000) / 10;
  return { value: share, decimals: Number.isInteger(share) ? 0 : 1 };
}

/** A time in seconds for a tile, « – » when there was nothing to time. */
function timed(answer: Answer | undefined, value: number | null | undefined) {
  if (!answer) return { figure: undefined };
  if (value == null) return { figure: { word: "–" } };
  return { figure: { value: value / 1000, decimals: value < 1000 ? 2 : 1 }, unit: "s" };
}

function Chart({ days, waiting }: { days: Answer["days"] | undefined; waiting: boolean }) {
  if (!days) return <Skeleton className={cn(CHART_HEIGHT, "w-full rounded-[14px]")} />;
  if (days.every((day) => day.median_ms === null)) {
    return (
      <EmptyChart className={CHART_HEIGHT} title={`Aucune mise au propre ces ${days.length} derniers jours.`}>
        La courbe apparaîtra dès la première dictée.
      </EmptyChart>
    );
  }
  const most = Math.max(1, ...days.map((day) => day.median_ms ?? 0));
  const step = STEPS.find((one) => most / one <= 4) ?? most;
  const top = Math.ceil(most / step) * step;
  const data = days.map((day) => ({ day: day.day, median: day.median_ms }));
  // Un jour seul entre deux jours vides n'a pas de trait : on lui laisse son point, comme au dernier jour.
  const alone = (index: number) => index === data.length - 1 || (data[index - 1]?.median == null && data[index + 1]?.median == null);
  return (
    <ChartContainer
      config={CHART}
      className={cn(CHART_HEIGHT, "aspect-auto w-full transition-opacity", waiting && "opacity-40")}
      role="img"
      aria-label={`Temps de mise au propre par jour, ${days.length} jours. Le plus long : ${seconds(most)} s.`}
    >
      <LineChart data={data} margin={{ top: 8, right: 16, bottom: 0, left: 0 }} accessibilityLayer>
        <CartesianGrid vertical={false} stroke="var(--border)" />
        <XAxis dataKey="day" tickLine={false} axisLine={false} tickMargin={10} minTickGap={24} interval="preserveEnd" tickFormatter={dayName} />
        <YAxis width={44} tickLine={false} axisLine={false} tickMargin={6} domain={[0, top]} ticks={Array.from({ length: Math.round(top / step) + 1 }, (_, index) => index * step)} tickFormatter={(value: number) => `${seconds(value)} s`} />
        <ChartTooltip cursor={{ stroke: "var(--border)" }} content={<Said say={(value) => `${seconds(value)} s`} />} />
        <Line
          dataKey="median"
          type="monotone"
          stroke="var(--color-median)"
          strokeWidth={2}
          connectNulls={false}
          dot={(dot: { cx?: number; cy?: number; index?: number; value?: unknown }) =>
            dot.value != null && dot.index !== undefined && alone(dot.index) ? <circle key={dot.index} cx={dot.cx} cy={dot.cy} r={5} fill="var(--color-median)" stroke="#fff" strokeWidth={2} /> : <g key={dot.index} />
          }
          activeDot={{ r: 5, fill: "var(--color-median)", stroke: "#fff", strokeWidth: 2 }}
          isAnimationActive={false}
        />
      </LineChart>
    </ChartContainer>
  );
}

function Failures({ failures }: { failures: Answer["failures"] | undefined }) {
  if (!failures) return <Rows />;
  if (failures.length === 0) return <Nothing quiet title="Rien n’a échoué." />;
  return (
    <ul className="text-[14px]">
      {failures.map((one) => (
        <li key={one.code} className="flex h-10 items-center justify-between gap-4 border-t first:border-t-0">
          <span className="truncate" title={failure(one.code)}>
            {failure(one.code)}
          </span>
          <b className="font-semibold tabular-nums">{count(one.count)}</b>
        </li>
      ))}
    </ul>
  );
}

function Versions({ versions }: { versions: Answer["versions"] | undefined }) {
  if (!versions) return <Rows />;
  if (versions.length === 0) return <Nothing quiet title="Aucun Mac n’a encore appelé le serveur." />;
  const most = Math.max(1, ...versions.map(({ macs }) => macs));
  return (
    <ul className="grid gap-2 text-[14px]">
      {versions.map(({ version, macs }) => (
        <li key={version} className="grid h-8 grid-cols-[112px_minmax(0,1fr)_40px] items-center gap-3">
          <span className="truncate" title={`Souffle ${version}`}>
            Souffle {version}
          </span>
          <Bar share={macs / most} />
          <b className="text-right font-semibold tabular-nums">{count(macs)}</b>
        </li>
      ))}
    </ul>
  );
}

/** A bar as long as its share. React writes its width through the CSSOM: no `style` attribute is ever in the HTML. */
function Bar({ share }: { share: number }) {
  return <i className="block h-3 rounded-r-[4px] bg-lime-600" style={{ width: `${Math.max(2, share * 100)}%` }} />;
}

function Rows() {
  return (
    <div className="grid gap-2">
      {[0, 1, 2].map((index) => (
        <Skeleton key={index} className="h-8 w-full" />
      ))}
    </div>
  );
}

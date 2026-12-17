// The pieces every screen shares: a panel, a number tile, the choice of days, a kind of feedback, the words for nothing.
import type { ReactNode } from "react";

import { Badge } from "@/components/ui/badge";
import { Card } from "@/components/ui/card";
import { Empty, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { NumberTicker } from "@/components/ui/number-ticker";
import { Skeleton } from "@/components/ui/skeleton";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { cn } from "@/lib/utils";
import { dayName } from "@/lib/words";
import { Mascot } from "./Mascot";

/** A skeleton inside a line of text, where a block may not stand. */
export function Hold({ className }: { className?: string }) {
  return <span data-slot="skeleton" aria-hidden="true" className={cn("inline-block animate-pulse rounded-md bg-muted align-middle", className)} />;
}

/** A card with its title, what stands at its right, and its content. Every card of the office has these paddings. */
export function Panel({ title, aside, className, children }: { title?: ReactNode; aside?: ReactNode; className?: string; children: ReactNode }) {
  return (
    <Card className={cn("min-w-0 gap-0 rounded-xl border border-border px-5 py-5 shadow-none ring-0 @min-[640px]/inset:px-6 @min-[640px]/inset:py-6", className)}>
      {title && (
        <header className="mb-5 flex min-h-6 flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
          <h2 className="text-[15px] leading-6 font-semibold text-balance text-ink">{title}</h2>
          {aside && <span className="text-[13px] leading-5 text-muted-foreground">{aside}</span>}
        </header>
      )}
      {children}
    </Card>
  );
}

/** A figure: a number the tile counts up to, or a word when there is no number (« – »). */
export type Figure = { value: number; decimals?: number } | { word: string };

/** One number, what it counts and what it compares to. Waiting, it keeps its size: the page never jumps. */
export function Tile({ label, figure, unit, note, main = false, waiting, className }: { label: string; figure?: Figure | undefined; unit?: string | undefined; note?: string | undefined; main?: boolean; waiting: boolean; className?: string }) {
  return (
    <div className={cn("min-w-0 rounded-xl border px-5 py-5 @min-[640px]/inset:px-6", main ? "border-lime-200 bg-lime-200 text-lime-950" : "border-border bg-card", className)}>
      <p className={cn("truncate text-[13px] leading-5 font-medium", main ? "text-lime-800" : "text-muted-foreground")}>{label}</p>
      <div className="mt-3 flex h-11 items-baseline gap-1.5 whitespace-nowrap">
        {figure === undefined ? (
          <Skeleton className={cn("h-9 w-28 self-center rounded-[10px]", main && "bg-lime-300/60")} />
        ) : (
          <>
            <span className={cn("font-heading text-[40px] leading-11 font-bold tracking-[-0.02em] tabular-nums transition-opacity", waiting && "opacity-40")}>
              {"word" in figure ? figure.word : <NumberTicker value={figure.value} decimalPlaces={figure.decimals ?? 0} />}
            </span>
            {unit && <span className="font-heading text-[20px] leading-none font-bold tracking-[-0.01em]">{unit}</span>}
          </>
        )}
      </div>
      <div className={cn("mt-1 h-5 truncate text-[13px] leading-5 tabular-nums", main ? "text-lime-800" : "text-muted-foreground")}>
        {note === undefined ? <Hold className={cn("h-3 w-24", main && "bg-lime-300/60")} /> : note}
      </div>
    </div>
  );
}

/** A choice among a few, side by side (the days a screen speaks of, the feedback shown). */
export function Choice<T extends string>({ label, options, chosen, onChoose }: { label: string; options: readonly { value: T; label: ReactNode }[]; chosen: T; onChoose: (value: T) => void }) {
  return (
    <Tabs value={chosen} onValueChange={(value) => onChoose(value as T)}>
      <TabsList aria-label={label} className="h-10! rounded-[12px] bg-surface p-1">
        {options.map((option) => (
          <TabsTrigger
            key={option.value}
            value={option.value}
            className="h-8 flex-none rounded-[9px] px-3.5 text-[13px] font-semibold text-muted-foreground tabular-nums hover:text-ink focus-visible:ring-2 focus-visible:ring-lime-600 data-active:bg-white data-active:text-ink data-active:shadow-[0_1px_3px_rgb(20_20_20/0.1)]"
          >
            {option.label}
          </TabsTrigger>
        ))}
      </TabsList>
    </Tabs>
  );
}

export type Days = "7" | "30" | "90";
const PERIODS = (["7", "30", "90"] as const).map((days) => ({ value: days, label: `${days} jours` }));

export function Period({ chosen, onChoose }: { chosen: Days; onChoose: (days: Days) => void }) {
  return <Choice label="Période" options={PERIODS} chosen={chosen} onChoose={onChoose} />;
}

const TONES = {
  red: "bg-red-ground text-red-text",
  sun: "bg-sun-ground text-sun-text",
  lime: "bg-lime-100 text-lime-800",
  "": "bg-surface text-muted-foreground",
} as const;

export type Tone = keyof typeof TONES;

export function Tag({ tone, children }: { tone: Tone; children: ReactNode }) {
  return <Badge className={cn("h-6 rounded-full px-2.5 text-[12px] font-semibold", TONES[tone])}>{children}</Badge>;
}

/**
 * What a piece of a screen says when there is nothing: the mascot and a sentence, centred, on the card itself (no box in
 * a box). `quiet` is the one-line form for a list inside a card that holds other things.
 */
export function Nothing({ title, children, quiet = false, className }: { title: string; children?: ReactNode; quiet?: boolean; className?: string }) {
  if (quiet) {
    return (
      <p className={cn("flex items-center gap-2.5 py-2 text-[14px] text-muted-foreground", className)}>
        <span aria-hidden="true" className="size-2 shrink-0 rounded-full bg-lime-400" />
        {title}
      </p>
    );
  }
  return (
    <Empty className={cn("gap-0 rounded-none border-0 p-6", className)}>
      <EmptyHeader className="max-w-[340px] gap-1">
        <EmptyMedia className="mb-3">
          <Mascot className="h-11" />
        </EmptyMedia>
        <EmptyTitle className="text-[15px] leading-6 font-semibold text-balance text-ink">{title}</EmptyTitle>
        {children && <EmptyDescription className="text-[13px] leading-5 text-pretty">{children}</EmptyDescription>}
      </EmptyHeader>
    </Empty>
  );
}

/** A chart with nothing to draw yet: its empty grid at the chart's height, and the words over it. Nothing moves later. */
export function EmptyChart({ title, children, className }: { title: string; children?: ReactNode; className?: string }) {
  return (
    <div className={cn("relative grid min-w-0 place-items-center", className)}>
      <div aria-hidden="true" className="absolute inset-x-0 top-2 bottom-7 flex flex-col justify-between">
        {[0, 1, 2, 3, 4].map((line) => (
          <span key={line} className={cn("border-t", line === 4 ? "border-border" : "border-dashed border-border/70")} />
        ))}
      </div>
      <Nothing title={title} className="relative w-auto max-w-[calc(100%-2rem)] flex-none bg-white px-6 py-4">
        {children}
      </Nothing>
    </div>
  );
}

/** The bubble over a day: its date, then the value in words. */
export function Said({ active, payload, label, say }: { active?: boolean; payload?: readonly { value?: unknown }[]; label?: unknown; say: (value: number) => string }) {
  const value = payload?.[0]?.value;
  if (!active || typeof value !== "number" || typeof label !== "string") return null;
  return (
    <div className="rounded-[10px] bg-ink px-3 py-2 text-[12px] leading-4 text-white shadow-lg">
      <p className="font-semibold">{dayName(label)}</p>
      <p className="mt-0.5 text-white/75 tabular-nums">{say(value)}</p>
    </div>
  );
}

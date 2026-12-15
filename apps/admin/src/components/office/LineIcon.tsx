// The icons of the Mac app (`LineIcon+Drawing.swift`), on the same 24-point grid. One drawn here is drawn there first.
import { cn } from "@/lib/utils";

const LINES = {
  grid: [[4, 4], [13.5, 4], [4, 13.5], [13.5, 13.5]]
    .map(([x, y]) => `M${x! + 1.8} ${y}h2.9a1.8 1.8 0 0 1 1.8 1.8v2.9a1.8 1.8 0 0 1-1.8 1.8h-2.9a1.8 1.8 0 0 1-1.8-1.8v-2.9a1.8 1.8 0 0 1 1.8-1.8z`)
    .join(""),
  bubble: "M6.5 4.5h11a3.5 3.5 0 0 1 3.5 3.5v6a3.5 3.5 0 0 1-3.5 3.5h-11A3.5 3.5 0 0 1 3 14V8a3.5 3.5 0 0 1 3.5-3.5zM7.5 17.5V21L12 17.5",
  people: "M12.5 8.5a3.5 3.5 0 1 1-7 0a3.5 3.5 0 1 1 7 0zM2.8 20a6.2 6.2 0 0 1 12.4 0M15.6 5.05a3.5 3.5 0 0 1 0 6.9M17.9 14.5a6.2 6.2 0 0 1 3.3 5.5",
  clock: "M20.5 12a8.5 8.5 0 1 1-17 0a8.5 8.5 0 1 1 17 0zM12 7.5V12l3 2",
  search: "M17 10.5a6.5 6.5 0 1 1-13 0a6.5 6.5 0 1 1 13 0zM15.3 15.3l5.2 5.2",
};

export type LineIconName = keyof typeof LINES;

export function LineIcon({ name, className }: { name: LineIconName; className?: string }) {
  return (
    <svg viewBox="0 0 24 24" className={cn("size-5 shrink-0", className)} aria-hidden="true">
      <path d={LINES[name]} fill="none" stroke="currentColor" strokeWidth={1.9} strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

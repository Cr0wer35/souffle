// The mascot, same drawing as packages/design/animations, still.
import { cn } from "@/lib/utils";

export function Mascot({ className }: { className?: string }) {
  return (
    <svg viewBox="-40 -8 80 168" className={cn("block h-8 w-auto shrink-0 overflow-visible", className)} aria-hidden="true">
      <rect x="-32" y="0" width="64" height="150" rx="32" className="fill-lime-400" />
      <ellipse cx="-16" cy="26" rx="6" ry="13" className="fill-white opacity-45" />
      <ellipse cx="-12" cy="50" rx="6.5" ry="9" className="fill-ink" />
      <ellipse cx="12" cy="50" rx="6.5" ry="9" className="fill-ink" />
      <circle cx="-10" cy="46" r="2.3" className="fill-white" />
      <circle cx="14" cy="46" r="2.3" className="fill-white" />
      <path d="M-7 70q7 6 14 0" className="fill-none stroke-ink" strokeWidth={4} strokeLinecap="round" />
    </svg>
  );
}

/** The name, as the side bar and the door write it. */
export function Logo({ className }: { className?: string }) {
  return (
    <span className={cn("flex items-center gap-2.5 font-heading text-[22px] leading-none font-bold tracking-[-0.02em] text-ink", className)}>
      <Mascot className="h-[34px]" />
      souffle
    </span>
  );
}

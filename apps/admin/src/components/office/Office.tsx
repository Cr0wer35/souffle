// A screen of the back office: the side bar, a top bar with the title and what stands beside it, the content or its failure.
import { useEffect, useState, type CSSProperties, type ReactNode } from "react";

import { Button } from "@/components/ui/button";
import { Empty, EmptyContent, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { Separator } from "@/components/ui/separator";
import {
  Sidebar,
  SidebarContent,
  SidebarFooter,
  SidebarGroup,
  SidebarHeader,
  SidebarInset,
  SidebarMenu,
  SidebarMenuBadge,
  SidebarMenuButton,
  SidebarMenuItem,
  SidebarProvider,
  SidebarRail,
  SidebarTrigger,
  useSidebar,
} from "@/components/ui/sidebar";
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from "@/components/ui/tooltip";
import { leave, readInbox } from "@/lib/api";
import { cn } from "@/lib/utils";
import { LineIcon, type LineIconName } from "./LineIcon";
import { Logo, Mascot } from "./Mascot";

const SCREENS = [
  { key: "today", label: "Aujourd’hui", path: "/", icon: "grid" },
  { key: "feedback", label: "Retours", path: "/retours", icon: "bubble" },
  { key: "people", label: "Personnes", path: "/personnes", icon: "people" },
  { key: "performance", label: "Performance", path: "/performance", icon: "clock" },
] as const satisfies readonly { key: string; label: string; path: string; icon: LineIconName }[];

export type Screen = (typeof SCREENS)[number]["key"];

interface Props {
  title: string;
  here: Screen;
  /** Feedback waiting for an answer, for screens that read it anyway; the others leave it out and the bar reads it. */
  waiting?: number | undefined;
  /** Where the reading stands; written on the page (`data-screen`) for `scripts/photograph.mjs`. */
  state: "loading" | "ready" | "failed";
  onRetry?: () => void;
  beside?: ReactNode;
  children: ReactNode;
}

/** 240 px open; 64 px closed: a 40 px square for each item, 12 px on each side. */
const WIDTHS = { "--sidebar-width": "15rem", "--sidebar-width-icon": "4rem" } as CSSProperties;

export function Office({ title, here, waiting, state, onRetry, beside, children }: Props) {
  // Le volet garde l'état laissé la dernière fois (le cookie que pose le composant).
  const [open] = useState(() => !document.cookie.split("; ").includes("sidebar_state=false"));
  return (
    <TooltipProvider delay={400}>
      <SidebarProvider defaultOpen={open} style={WIDTHS}>
        <Side here={here} waiting={waiting} />
        <SidebarInset data-screen={state} className="@container/inset min-w-0">
          <header className="sticky top-0 z-20 flex h-14 shrink-0 items-center gap-3 border-b bg-background/90 px-4 backdrop-blur-md @min-[640px]/inset:px-6 @min-[1024px]/inset:px-8">
            <Toggle />
            <Separator orientation="vertical" className="my-auto h-5! self-center!" />
            <h1 className="min-w-0 truncate font-heading text-[18px] leading-none font-bold tracking-[-0.015em]">{title}</h1>
            {beside && <div className="ml-auto hidden shrink-0 @min-[640px]/inset:block">{beside}</div>}
          </header>
          <div className="w-full max-w-[1520px] px-4 pt-5 pb-12 @min-[640px]/inset:px-6 @min-[640px]/inset:pt-6 @min-[1024px]/inset:px-8 @min-[1024px]/inset:pt-8">
            {beside && <div className="mb-5 @min-[640px]/inset:hidden [&_[data-slot=tabs]]:w-full [&_[data-slot=tabs-list]]:w-full [&_[data-slot=tabs-trigger]]:flex-1">{beside}</div>}
            {state === "failed" ? <Failed onRetry={onRetry} /> : children}
          </div>
        </SidebarInset>
      </SidebarProvider>
    </TooltipProvider>
  );
}

/** The way to fold the side bar, with its name and its shortcut. */
function Toggle() {
  const { open, isMobile } = useSidebar();
  return (
    <Tooltip>
      <TooltipTrigger render={<SidebarTrigger className="size-8 rounded-[10px] text-muted-foreground hover:bg-surface hover:text-ink focus-visible:ring-2 focus-visible:ring-lime-600 [&_svg]:size-[18px]" />} />
      <TooltipContent side="bottom" align="start" className="gap-2 rounded-[8px] bg-ink px-2.5 py-1.5 text-[12px] text-white">
        {isMobile ? "Ouvrir le menu" : open ? "Replier le menu" : "Déplier le menu"}
        {!isMobile && <kbd className="rounded-[4px] bg-white/15 px-1.5 py-px font-sans text-[11px] font-medium">⌘B</kbd>}
      </TooltipContent>
    </Tooltip>
  );
}

/** Same square for every item, open or folded: the icon stays on one column, the white of the active item stays inside. */
const ITEM = cn(
  "relative h-10 gap-3 rounded-[12px] px-2.5 text-[14px] font-medium text-muted-foreground transition-colors",
  "hover:bg-white/60 hover:text-ink active:bg-white",
  "data-active:bg-white data-active:font-semibold data-active:text-ink data-active:shadow-[0_1px_2px_rgb(20_20_20/0.06),0_0_0_1px_rgb(20_20_20/0.03)]",
  "focus-visible:ring-2 focus-visible:ring-lime-600",
  "group-data-[collapsible=icon]:size-10! group-data-[collapsible=icon]:justify-center group-data-[collapsible=icon]:p-0! group-data-[collapsible=icon]:[&>span]:hidden",
  "[&_svg]:size-5",
);

function Side({ here, waiting }: { here: Screen; waiting: number | undefined }) {
  const counted = useWaiting(waiting);
  return (
    <Sidebar collapsible="icon">
      <SidebarHeader className="h-14 justify-center px-3 py-0">
        <a href="/" aria-label="Souffle, aujourd’hui" className="flex h-10 items-center rounded-[12px] px-2.5 focus-visible:ring-2 focus-visible:ring-lime-600 focus-visible:outline-none group-data-[collapsible=icon]:w-10 group-data-[collapsible=icon]:justify-center group-data-[collapsible=icon]:px-0">
          <Logo className="group-data-[collapsible=icon]:hidden" />
          <Mascot className="hidden h-[30px] group-data-[collapsible=icon]:block" />
        </a>
      </SidebarHeader>
      <SidebarContent>
        <SidebarGroup className="px-3 pt-2 pb-0">
          <SidebarMenu className="gap-1">
            {SCREENS.map(({ key, label, path, icon }) => (
              <SidebarMenuItem key={key}>
                <SidebarMenuButton render={<a href={path} aria-current={key === here ? "page" : undefined} />} isActive={key === here} tooltip={label} className={ITEM}>
                  <LineIcon name={icon} />
                  <span>{label}</span>
                  {key === "feedback" && counted > 0 && (
                    <i aria-hidden="true" className="absolute top-2 right-2 hidden size-2 rounded-full bg-lime-500 ring-2 ring-sidebar group-data-[collapsible=icon]:block" />
                  )}
                </SidebarMenuButton>
                {key === "feedback" && counted > 0 && (
                  <SidebarMenuBadge className="top-2.5! right-2.5 h-5 min-w-6 rounded-full bg-lime-400 px-1.5 text-[12px] font-semibold text-lime-950 peer-hover/menu-button:text-lime-950 peer-data-active/menu-button:text-lime-950">
                    {counted}
                    <span className="sr-only"> à lire</span>
                  </SidebarMenuBadge>
                )}
              </SidebarMenuItem>
            ))}
          </SidebarMenu>
        </SidebarGroup>
      </SidebarContent>
      <SidebarFooter className="px-3 pt-2 pb-4">
        <SidebarMenu>
          <SidebarMenuItem>
            <SidebarMenuButton onClick={() => void leave()} tooltip="Se déconnecter" className={cn(ITEM, "text-[13px]")}>
              <LeaveIcon />
              <span>Se déconnecter</span>
            </SidebarMenuButton>
          </SidebarMenuItem>
        </SidebarMenu>
      </SidebarFooter>
      <SidebarRail />
    </Sidebar>
  );
}

/** The same line as the other icons: a door, and the way out of it. */
function LeaveIcon() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path d="M14 4.5H7.5a2.5 2.5 0 0 0-2.5 2.5v10a2.5 2.5 0 0 0 2.5 2.5H14M11 12h9.5M17 8.5l3.5 3.5-3.5 3.5" fill="none" stroke="currentColor" strokeWidth={1.9} strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

/** How many feedbacks wait: given by the screen when it reads them, read here otherwise. */
function useWaiting(given: number | undefined): number {
  const [read, setRead] = useState(0);
  useEffect(() => {
    if (given !== undefined) return;
    readInbox().then(({ waiting }) => setRead(waiting), () => undefined);
  }, [given]);
  return given ?? read;
}

function Failed({ onRetry }: { onRetry?: (() => void) | undefined }) {
  return (
    <Empty role="alert" className="min-h-[360px] gap-5 rounded-xl border border-solid border-border p-8">
      <EmptyHeader className="gap-0">
        <EmptyMedia className="mb-4">
          <Mascot className="h-14 -rotate-6" />
        </EmptyMedia>
        <EmptyTitle className="font-heading text-[19px] leading-7 font-bold tracking-[-0.01em] text-balance">Impossible de lire les chiffres.</EmptyTitle>
      </EmptyHeader>
      <EmptyContent>
        <Button onClick={onRetry} className="h-10 rounded-[12px] px-5 font-semibold">
          Réessayer
        </Button>
      </EmptyContent>
    </Empty>
  );
}

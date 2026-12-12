---
validated: yes
branch: feature/home-window
services: macos
track: full
---

# home-window: a main window you resize, a sidebar you fold, and the whole history to read

## Context
Mathis (2026-12-12, with Wispr Flow screenshots as reference): the window cannot be resized; the sidebar should
fold to icons and unfold with a small animation; past dictations should be readable in full, grouped by date with
their time, in a scrolling list.

## Decisions
- The window opens at its current size (1000 × 660), which is also its minimum: no pane overflows. It grows freely;
  macOS remembers its size and place (Claude, 2026-12-12).
- The sidebar folds to icons with a button beside the window controls and ⌃⌘S, the standard macOS shortcut; the
  choice is remembered (Claude, 2026-12-12).
- A new « Historique » tab lists the kept dictations by day, newest first, full text, selectable, with a search
  and a copy button on hover; Accueil's « Récemment » links to it (Mathis, 2026-12-12).

## Phases

### Phase 1: resizable window and folding sidebar
Services: macos
Sensitive: no
Structure: `AppWindow` takes an optional resizing policy (minimum size, autosave name); `HomeModel.sidebarCollapsed`.
Interfaces: `AppWindow(title:transparentTitlebar:resizing:rootView:)`, `AppWindow.Resizing`.
- [x] Window resizable from 1000 × 660, frame remembered.
- [x] Sidebar folds to icons (tooltips on icons), spring animation, ⌃⌘S, state remembered.
Verification: `make build`; `--render-screens` with the sidebar folded and unfolded; live: resize, fold, relaunch.

### Phase 2: the whole history
Services: macos
Sensitive: no
Structure: `SouffleCore/HistoryDays.swift` (pure, tested: group records by local day, newest first, search);
`Home/Panes/HistoryPane.swift`; Lottie icon `icon-history`.
Interfaces: `HistoryDays.group(_:calendar:matching:) -> [HistoryDays.Day]`.
- [x] Grouping and search in the core, with tests (midnight, order, search ignoring case and accents).
- [x] Historique pane: day headers (Aujourd'hui, Hier, date), time, app, full text, copy on hover, empty states.
- [x] « Tout voir » from Accueil.
States: empty history; history turned off (link to Confidentialité); no search result.
Verification: `make test`; `--render-screens` of the pane; live: scroll a long history, copy a dictation.

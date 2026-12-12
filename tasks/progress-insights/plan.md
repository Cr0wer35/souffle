---
validated: yes
branch: feature/progress-insights
services: macos
track: lean
---

# progress-insights: Progression shows months of activity, the longest streak and what Souffle is used for

## Context
Mathis (2026-12-12, Wispr Flow "Insights" screenshot as reference): a calendar of activity over several months, the
longest streak beside the current one, and usage split by kind of app (messages, e-mails, AI prompts, documents).
Today `ProgressSnapshot` keeps every active day but words for the last 7 days only, and no kind of app.

## Decisions
- Words per day are kept for 371 days (53 weeks), enough for the calendar; older days only stay as active days
  (Claude, 2026-12-12).
- The kind of app is the existing `AppStyle` of the dictation (bundle ID → style), counted per style in the snapshot;
  nothing new is read from the app. Old snapshots decode with empty counts (Claude, 2026-12-12).
- This phase is the tested core only; the screens come in a second phase, designed by Claude (Claude, 2026-12-12).

## Phases

### Phase 1: the numbers behind the new Progression, tested
Services: macos
Sensitive: no
Structure: `SouffleCore/Progress/`: `ProgressSnapshot` (words per day kept 371 days, `wordsByStyle`, `dictationsByStyle`,
backward-compatible decoding), `Streak.longest(_:calendar:)`, new `ActivityCalendar.swift` (weeks × weekdays grid of
`(day, words, level 0…4)` ending today, week starting on Monday), new `UsageByStyle.swift` (shares per `AppStyle`,
sorted, percentages summing to 100). The pipeline passes the style it already computes.
Interfaces: `ProgressSnapshot.record(words:appName:style:at:calendar:goal:)` (style optional, default nil = neutral),
`ProgressStore.record(words:appName:style:)`, `Streak.longest(_ active: Set<DayKey>, calendar:) -> Int`,
`ActivityCalendar(words: [DayKey: Int], weeks: Int, now: Date, calendar:)`, `UsageByStyle(counts: [AppStyle: Int])`.
- [x] Snapshot: longer word history, counts per style, decoding of today's files unchanged (test with a saved JSON).
- [x] `Streak.longest` with tests (gaps, single day, empty).
- [x] `ActivityCalendar` with tests (Monday start, today in the last column, levels by quartile, daylight saving).
- [x] `UsageByStyle` with tests (rounding to 100 %, empty).
- [x] Pipeline and store pass the style (`AppStyle.forApp(bundleID:)` already computed in `DictationPipeline`).
Verification: `make test` from the repo root.

### Phase 2: the new Progression page
Services: macos
Sensitive: no
Structure: `Progress/ActivityCalendarCard.swift`, `Progress/UsageCard.swift`; `ProgressPane` scrolls, its content
(`ProgressContent`) is rendered apart for `--render-screens`; `ProgressStore` exposes the longest streak, the calendar and
the usage.
Interfaces: `ProgressStore.longestStreak()`, `ProgressStore.activity(weeks:)`, `ProgressStore.usage`.
- [x] Level and streak with the record; 26-week activity calendar (month and weekday labels, legend, day tooltips);
  usage by kind of app; the four stats; badges.
Verification: `--render-screens` (home-progress-content); live: a dictation lights today's square.

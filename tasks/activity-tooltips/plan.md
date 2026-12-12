---
validated: yes
---

# Activity calendar: say what each day holds

Mathis, 2026-12-12: « quand tu passes la petite souris, on a fait combien de dictées ? … je sais pas réellement ce
que ça veut dire. »

- Progress counts dictations per day (`dictationsByDay`, kept like `wordsByDay`; older files read with none).
- Hovering a day shows a bubble at once: the date, « 6 dictées · 184 mots », « Objectif atteint » when it is.
  Days from before this version show the words only (their dictation count is unknown, never invented).
- The legend says what the shades measure: « Mots par jour : moins … plus ».

## Verification

- [x] `make test` (dictations per day, old file), render of the progress page with a hovered day.
- [x] Mathis, live (2026-12-12): hover today's square in Progression.

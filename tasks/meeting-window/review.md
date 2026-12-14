# Review: meeting-window

## Review of 2026-12-14 (fresh context, Opus, diff 6c777d8..e623722)

Every finding is fixed as written below; the fixes wait for their own review.

| # | Severity | Finding | Fix and proof |
|---|---|---|---|
| 1 | critical | A dead key (^, ¨) being typed in « Mes notes » was wiped by the recording clock | The editor leaves its text alone while a composition is open; « fête » replayed in the real window with the clock moving |
| 2 | critical | Notes the disk refused until the end were lost while the app said « Réunion enregistrée » | Handed to `UserNoteDrafts`, which keeps and retries them, also when Souffle quits; the window says it; bench `notes-refused`, red before |
| 3 | major | The echo filter removed real answers on speakers | Compares the time of each word, needs 5 words (or half the passage), judges the minutes around; nine cases, red before; real meetings: 880 words left instead of 876, 120 instead of 100 |
| 4 | major | After a failed question the keyboard moved to the notes | The notes do not take it while a question is in its field; replayed in the real window |
| 5 | major | Notes edited on the page were not found by the search | The search reads the text being shown |
| 6 | major | A refused deletion lost unsaved notes | Forgotten only once deleted |
| 7 | major | Renaming a long meeting lagged | Nothing is rendered to know whether « Copier » is empty |
| 8 | minor | A meeting could become editable before being read again | Read again whenever a load is running; an older load never replaces a newer one |
| 9 | minor | The privacy line under the notes was incomplete | « … et quand vous lui posez une question » |
| 10 | minor | Unused code | Removed |

MAX SEVERITY: critical
VERDICT: ship: no
Ship allowed: no

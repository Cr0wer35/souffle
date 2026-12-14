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

## Review of 2026-12-14, second (fresh context, Opus, diff 3acdb11..7962ece)

The ten findings above are closed. Three major and five minor ones remained; all are fixed after the review, test first
where it is tested. The fixes themselves, « Suggestion » by default and the style pass (`e26cb52`) are outside the range
reviewed.

| # | Severity | Finding | Fix and proof |
|---|---|---|---|
| 1 | major | With headphones, a short sentence said together with the others was removed when they speak little: the passage was its own proof | The words a passage repeats no longer count against it, and the others must have said 30 more words, nearby or in the whole meeting; four sentences, red before. Real meetings: 880 words kept as before, 116 instead of 120; a 20-word trial recording now keeps its echo |
| 2 | major | Notes the disk refused were lost when the Notetaker was turned off | The drafts belong to `AppDelegate`, and are written when Souffle quits, Notetaker on or off |
| 3 | major | A report could be written without the last notes, refused by the disk | The writer reads the notes as shown; bench `notes-refused` checks what the report reads and, apart, what the disk keeps |
| 4 | minor | Half of a long echo could stay | A certain echo is followed word by word to its end; red before |
| 5 | minor | The typing of the animated cards could stutter | Each frame is drawn 1 ms after its change |
| 6 | minor | The cards played in a hidden window | Still when the window is closed or in the background |
| 7 | minor | With Tab turned off, the cards still said « Tab » | They name the correction key |
| 8 | minor | One refused write was said, or cleared, for every meeting | Each meeting has its own |

Not checked in the running app: the call window during a real call, VoiceOver, quitting with a slow disk.

MAX SEVERITY: major
VERDICT: ship: yes
Ship allowed: yes

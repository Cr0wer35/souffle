# Corpus for dictation

Sentences written for this purpose, as a transcription gives them: nothing here was said by a real user.

- `tune.txt`: the sentences the prompt may be adjusted on. `check.txt`: never read while writing the prompt, only to score it.
- One entry: `@ <app> <tone or -> <kind>`, then one line per fact, `\n` for a line break:
  - `said:` a dictation, `asked:` a command (fn + ctrl); before it, `before:`, `selected:`, `after:`, `dictionary:`, `shortcut: trigger => text`
  - `=` the text that must be pasted, one line per accepted version
  - `+ a | b` one of these must be in it; `-` this must not (whole words); capitals are ignored in both
  - `lines: 3` how many lines are not empty
- Apps: `technical`, `message`, `mail`, `document`, `neutral`; tones: `formal`, `casual`, `veryCasual` (`-`: the app's own).
- Curly or straight apostrophes and the kind of space are not compared. What is judged is what would be pasted: the app's rules
  before and after the model are run too.
- Without `=`, a dictation that gains more than two words nobody said is wrong (the numbers of a list do not count), whatever else it holds.

Run: `ANTHROPIC_API_KEY=… ./scripts/dictation-bench/run.sh tune 3`.

Scores, « Rapide », five times each sentence (2026-12-17):

| Instructions | `tune` (265) | `check` (200) | Half under |
|---|---|---|---|
| Before | 253 | 191 | 0.5 s |
| Opening words kept, orders written as said, the choice over a selection said on its own line | 262 | 199 | 0.5 s |

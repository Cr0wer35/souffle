# Corpus for live correction

Lines written for this purpose, as people type them in French: nothing here was typed by a real user.

- `tune.txt`: the lines the prompt is adjusted on. `check.txt`: never read while writing the prompt, only to score it.
- One entry: `<app> <kind>`, then `> ` what is typed, then one `< ` line per accepted correction. No `< ` line: the line is
  right, or must be left alone; any change is a fault.
- Apps: `mail`, `message`, `document`, `neutral` (the same as `AppStyle`).
- Curly or straight apostrophes and the kind of space are not compared: nobody should see an underline for them.

Run: `./scripts/live-correction/bench/run.sh tune` (through the `claude` command line, with the app's model, effort and prompt).

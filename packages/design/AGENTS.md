# Souffle design package

The brand, shared by every app. `tokens.json` (W3C DTCG format) is the source of truth.

- Change a colour: edit `tokens.json`, run `make tokens`, commit both. Never edit the generated
  `apps/macos/Sources/Souffle/Brand/Theme.swift`; CI fails if it drifts from the tokens.
- No Node: the generator is plain Python 3. Style Dictionary can come with `apps/web` (CSS variables).

## Rules for every screen

- No accent bar on the edge of a card, a row or a bubble (Mathis, 2026-12-12: « je veux pas le truc border, il fait
  trop IA slop »). A chosen row shows a fill; a card stands out by its fill, its shadow or its content, never by a
  coloured stripe on one side.

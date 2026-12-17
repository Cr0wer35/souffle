# Souffle design package

The brand, shared by every app. `tokens.json` (W3C DTCG format) is the source of truth.

- Change a colour: edit `tokens.json`, run `make tokens`, commit both. Never edit the generated
  `apps/macos/Sources/Souffle/Brand/Theme.swift` and `src/styles/tokens.css` of `apps/web` and `apps/admin`; CI fails if one
  drifts from the tokens.
- `fonts/`: the app's two fonts cut down to what French needs, for both web apps. A font changed or a sign is missing:
  `python3 packages/design/fonts/generate.py` (needs `fonttools` and `brotli`).
- No Node: the generators are plain Python 3.

## The design canvas: « Souffle, le design »

Four pages, each in numbered sections: « Design system » (foundations, icons, components), « App » (each part of the app),
« Back-office » and « Site public »; a fifth, « Archives », for replaced mock-ups. One page loads only its own boards: the whole
canvas on one page froze the Mac (Mathis, 2026-12-15). A new section names its page in `sections()` of `canvas/build.py`. Everything comes from the real app, site and back office, so it
cannot drift from them.

- After a change of interface, in the app or on the site: read `project/canvas.json` of the live artifact, save it, `make canvas LIVE=<that file>`, look at
  the boards, then publish the changed files of `packages/design/canvas/out/project` to the same artifact.
- `canvas/build.py` lays out, `boards.py` writes one board, `app_boards.py` and `foundations.py` hold the content. A new screen:
  one line in `app_boards.py`. `site_boards.py` turns the built pages of `apps/web` into boards, computer and phone: a new page
  is one line there. The back office is photographed by `apps/admin/scripts/photograph.mjs` into `canvas/office/`. Boards named `NN-…`, `Site-…` and `Main` belong to the script, unless they are in « Archives »; every other board is left as it is.
- A mock-up of something not built yet goes in a last section « À construire », added to `sections()` for the time it takes.
  Once built, the real screen joins its section and the mock-up moves to « Archives ».
- The fonts travel inside each board (a linked font file does not load online), cut to the characters used: the script needs
  `python3 -m pip install fonttools brotli`.
- A board over 2 MB stays blank on the canvas: the script refuses it. Split it, one state per board.

## Rules for every screen

- No macOS symbol (`Image(systemName:)`): every icon is one of `LineIcon`, drawn for Souffle (Mathis, 2026-12-14). A missing
  one is added in `LineIcon+Drawing.swift`, on its 24-point grid.
- No accent bar on the edge of a card, a row or a bubble (Mathis, 2026-12-12: « je veux pas le truc border, il fait
  trop IA slop »). A chosen row shows a fill; a card stands out by its fill, its shadow or its content, never by a
  coloured stripe on one side.

---
validated: yes
---

# Display typeface: Bricolage Grotesque

Mathis, 2026-12-12: picked Bricolage Grotesque (Mathieu Triay, French, OFL) from the typography board,
over Syne and Spectral. A fully custom typeface was ruled out (months of work for no user gain now).

## Scope

- Embed `BricolageGrotesque.ttf` (variable: opsz, wdth, wght) and its OFL licence in `Resources/Fonts`.
- `AppFont.display(size, weight)` for headlines, big numbers and the « souffle » logotype;
  Inter stays the text face. Falls back to SF Rounded if the font is missing.
- `headline()` uses the display face, bold, tracking -1 %.

## Verification

- [x] The bundle ships `BricolageGrotesque.ttf` in `Contents/Resources/Fonts`.
- [x] `--render-screens`: home, progress and onboarding titles, big numbers and the logotype are in Bricolage.
- [x] `make test` passes.

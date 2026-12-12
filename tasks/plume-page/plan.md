---
validated: yes
---

# Plume: one page for how Souffle writes for you

Mathis, 2026-12-12: « trois pages… ça fait beaucoup… il faut que ça soit simple d'utilisation » ; he validated the
proposal: Dictionnaire, Raccourcis and Style become one page, « Plume », with three parts.

- Sidebar: Accueil, Historique, Progression, Plume, then Réglages and Confidentialité (Réunions joins later).
- Plume: a switcher (Mots, Raccourcis, Ton) with the tab icons, the chosen part as a white card on a light rail.
- The three panes move into `Home/Plume/` as sections (history kept with `git mv`); their content is unchanged.
- Live correction's settings will be Plume's fourth part (`tasks/live-correction/plan.md`, Phase 5).

## Verification

- [x] `make build`; renders of the three parts reviewed.
- [ ] Mathis, live: open Plume, switch parts, add a word and a shortcut, change a tone.

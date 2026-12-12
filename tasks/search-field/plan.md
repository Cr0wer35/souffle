---
validated: yes
---

# One search field for every tab, opened with ⌘K

Mathis, 2026-12-12: « la barre de recherche, il faudra en faire une bien cool et sympa, avec des raccourcis comme
Commande K. Et pareil pour l'historique : il faudra avoir une sorte d'harmonie entre chaque page. »

## Scope

- `DesignSystem/SearchField.swift`: magnifier, placeholder, a « ⌘K » keycap while idle, the result count and a clear
  button while searching; lime border when focused. ⌘K focuses it (a hidden button's shortcut, inside Souffle's
  window only: no global keyboard listening). Esc clears, then gives focus back.
- History uses it now; the Réunions tab (Notetaker, `tasks/notetaker/design.md`) uses the same component.

## Verification

- [x] `make build`; `--render-screens`: History shows the field with the ⌘K keycap.
- [x] Mathis, live (2026-12-12): ⌘K in the History tab focuses the field; typing filters and shows the count; Esc clears, Esc again leaves.

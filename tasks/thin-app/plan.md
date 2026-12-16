---
validated: no
branch: feature/thin-app
services: server, macos
track: full
---

# thin-app: the server holds the intelligence, the apps stay light

## Context
Asked by Mathis on 2026-12-16: « L'application gère le moins possible de requêtes vers des serveurs externes. C'est tout le
serveur Rust qui doit gérer ça. […] L'idée, c'est que l'application macOS soit la plus légère possible […], que tout Rust le
fasse, comme ça ce sera plus rapide de faire l'application Windows. » Then: « regarde tout ce qu'on peut déléguer au serveur
pour que l'app soit la plus légère possible ».

Today the calls to Claude pass through the server, which holds the key, the limits and the cost, but the app writes the whole
request: instructions, model, schema, and the reading of the answer. That choice (Claude, 2026-12-12: « the prompts stay in the
app ») made sense for one app. A Windows app would write it all a second time.

It starts after « complet » is merged and online, and before Windows.

## Decisions
None yet: they are Mathis's, once the exploration is in.

## Phases
To be written by /plan, after exploration.

## Hypotheses

## Out of scope

## Rollback

## Open questions
1. The people who use their own API keys: today their texts never reach our server. Keep it (instructions written twice), or
   remove the option? Asked of Mathis on 2026-12-16, recommended: remove it.

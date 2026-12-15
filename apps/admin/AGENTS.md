# Souffle back office

Where the addresses of `SOUFFLE_ADMIN_EMAILS` read what people wrote and how the day goes. Astro, built to plain files: the
pages are empty shells, the numbers come from the Rust API at `/v1/admin` of the same address. It settles feedback and changes
nobody's account (`server/deploy/support.sh` does, and keeps a reason). Bun 1.4.5 or later: never npm, never node.

## Commands

- `bun run test`: types, then the build into `dist/`.
- `make admin` from the root: `http://localhost:4322`, against the API at `SOUFFLE_API` (default `http://127.0.0.1:8080`). That
  API needs `SOUFFLE_ADMIN_EMAILS=<you>`, `SOUFFLE_ADMIN_URL=http://localhost:4322` and `SOUFFLE_MAILER=console`, which prints
  the code. `scripts/demo.sql` fills an empty local database with invented people.
- `server/deploy/test-coolify.sh`: the built pages and the API behind a real Traefik, as on the VPS. Run it after a change to
  the policy of the pages, `Caddyfile.admin` or `compose.coolify.yaml`.
- `scripts/photograph.mjs`: the pictures of the design canvas (`packages/design/canvas/office/`). Run it after a change of look.
- `server/deploy/ship-admin.sh <host>`: puts it online.

## Where things go

`src/pages/` (markup and style) and `src/screens/` (one script per page, the only code that fills it) → `src/components/`,
`src/layouts/` → `src/lib/`: `api.ts` (the only file that calls the API, its types), `dom.ts` (fills a page), `words.ts` (numbers,
dates and names in French). Colours and fonts come from `packages/design`.

## Rules

- What a person wrote goes through `textContent` (`put` in `dom.ts`), never `innerHTML`: one script there would read every
  feedback. Repeated pieces are `<template>` in the page.
- The content policy (`astro.config.mjs`) allows this address alone: no font, picture, script or call from elsewhere, and no
  `style` attribute in the markup (`style.setProperty` from a script is fine).
- The session is a cookie no script can read, refused elsewhere than here; `signed_out` or `forbidden` leads to `/connexion`.
- Every screen says where it stands: cards in place while it waits, « Impossible de lire les chiffres. » with « Réessayer » when
  it fails, its own words when there is nothing.
- Never what people dictate: when, how many, how much. One exception, a dictation the person reported as wrong, whose texts
  they saw before sending: shown in « Retours » alone, never quoted in an answer, erased when settled, after 30 days at most.

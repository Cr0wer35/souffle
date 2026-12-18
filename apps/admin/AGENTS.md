# Souffle back office

Where the addresses of `SOUFFLE_ADMIN_EMAILS` read what people wrote and how the day goes. Astro, built to plain files: the
pages are empty shells, the numbers come from the Rust API at `/v1/admin` of the same address. It settles feedback, answers it by
e-mail (sent by the API, kept with the feedback), and makes the links that invite a friend (« Personnes »: three months
offered at the friend's first sign-in, applied by the API). It changes no account otherwise (`apps/api/deploy/support.sh` does, and keeps a reason). Bun 1.4.5 or later: never npm, never node.

## Commands

- `bun run test`: types, then the build into `dist/`.
- `make admin` from the root: `http://localhost:4322`, against the API at `SOUFFLE_API` (default `http://127.0.0.1:8080`). That
  API needs `SOUFFLE_ADMIN_EMAILS=<you>`, `SOUFFLE_ADMIN_URL=http://localhost:4322` and `SOUFFLE_MAILER=console`, which prints
  the code. `scripts/demo.sql` fills an empty local database with invented people.
- `apps/api/deploy/test-coolify.sh`: the built pages and the API behind a real Traefik, as on the VPS. Run it after a change to
  the policy of the pages, `Caddyfile.admin` or `compose.coolify.yaml`.
- `scripts/photograph.mjs`: the pictures of the design canvas (`packages/design/canvas/office/`). Run it after a change of look.
- `apps/api/deploy/ship-admin.sh <host>`: puts it online.

## Where things go

React with Tailwind v4 on shadcn/ui (Base UI), one island per page. `src/pages/` (one `<Shell>` and one screen,
`client:only="react"`) → `src/screens/*.tsx` (one screen per page, its own pieces in `src/screens/<screen>/`) → `src/components/office/` (the frame: side bar, top bar,
cards, empty states, mascot) and `src/components/ui/` (shadcn and Magic UI components, added with `bunx --bun shadcn@latest add`,
then translated and fitted to the brand) → `src/lib/`: `api.ts` (the only file that calls the API, its types), `reading.ts`
(reads a screen's numbers, the last answer wins), `words.ts` (numbers, dates and names in French). `src/styles/global.css` maps
shadcn's variables onto the tokens; colours and fonts come from `packages/design`, nowhere else.

## Rules

- What a person wrote is React text, never `dangerouslySetInnerHTML`: one script there would read every feedback.
- The content policy (`astro.config.mjs`) allows this address alone: no font, picture, script or call from elsewhere. Scripts
  stay locked to this address and Astro's hashes. `style-src-elem 'unsafe-inline'` lets components write their `<style>` at run
  time (Mathis, 2026-12-15); nothing else is relaxed, so no `style` attribute in the markup (React's `style={…}` goes through
  the CSSOM and is fine). The chart colours live in `global.css` (`[data-chart]`), so `ChartStyle` writes nothing.
- Grids answer to the width of the content (`@container/inset`), not of the window: the side bar takes its share.
- `[data-screen]` on the content says `loading`, `ready` or `failed`; `scripts/photograph.mjs` waits for `ready`.
- The session is a cookie no script can read, refused elsewhere than here; `signed_out` or `forbidden` leads to `/connexion`.
- Every screen says where it stands: cards in place while it waits, « Impossible de lire les chiffres. » with « Réessayer » when
  it fails, its own words when there is nothing.
- Never what people dictate: when, how many, how much. One exception, a dictation the person reported as wrong, whose texts
  they saw before sending: shown in « Retours » alone, never quoted in an answer, erased when settled, after 30 days at most.

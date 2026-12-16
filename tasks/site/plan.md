---
validated: yes (Mathis, 2026-12-14)
branch: feature/souffle-complet
services: web, design
track: full
---

# site: the public site, from the canvas to a real address

## Context
The site is drawn and approved (« ton design est vraiment top », Mathis, 2026-12-14): eight pages, on a computer and on a
phone, in section 15 of the canvas. Today they are HTML written by `packages/design/canvas/site_*.py`: nothing can be
visited, read by a search engine, or written to by someone who is not a programmer. This chantier makes it `apps/web/`.

## Decisions
- Astro, static pages, in `apps/web/` (roadmap). Astro 7.5, Node 22.23 or later (docs read 2026-12-14); no UI framework:
  every animation of the canvas is already CSS, and the menu and questions are `<details>`.
- One HTML for both sizes: `site_phone.py` becomes the `max-width: 760px` part of each component's style.
- **One source of truth**: once the site exists, the canvas draws its boards from it, and `site_*.py` is deleted.
- Fonts and pictures are served by the site itself: no request leaves for anybody else, so no cookie banner.
- « Pourquoi Souffle ? » is only in the footer; nothing says which models or providers are used; no invented review
  (Mathis, 2026-12-13 and 14).
- The 15 free days are put forward: under the buttons of the home opening and of every page's closing, and on the prices
  page (Mathis, 2026-12-15; replaces « the trial is never put forward »).
- Between 5 and 10 comparison pages may be written, every fact sourced, dated and true, starting with Dragon on the Mac
  (discontinued); Wispr Flow's French typography is tested before any claim (Mathis, 2026-12-15; replaces « no
  comparison with competitors »).
- « Offre limitée, 100 places » stays because the server caps it at 100; no countdown is shown (Mathis, 2026-12-15).
- Nothing is public without Mathis's yes: the beta address answered `noindex` until then. Mathis said yes on 2026-12-16:
  nothing is hidden any more, the `X-Robots-Tag` line of `apps/web/deploy/Caddyfile` is gone.
- The public site opens on the day anybody can install the app; until then only people with the beta address see it.
- Windows: a short form takes an e-mail (required) and a phone number (optional) to write the day Windows is ready
  (Mathis, 2026-12-15; replaces « no waiting list »).
- Visits are counted at launch from Caddy's logs, without the IP address, read with GoAccess: no script, no cookie
  (Mathis, 2026-12-15; replaces « Search Console is enough »).
- Souffle's domain is `trysouffle.com`, bought by Mathis on 2026-12-15: the site at its root, `api.` and `admin.` beside it.
  It moves there before the site opens to all. DNS at OVH (2026-12-15): `@`, `www`, `api`, `admin` in A to the VPS
  (92.222.181.68); Google Search Console holds the « Domaine » property, verified by a `google-site-verification` TXT on `@`
  that must stay. No sitemap is sent before the `noindex` goes away., then Search Console and Bing (Mathis, 2026-12-15;
  `apps/web/deploy/README.md`, « Moving to Souffle's own domain »).
- Three articles on opening day, read by Mathis (Mathis, 2026-12-14)

## Hypotheses
- The canvas's CSS moved as it is into Astro gives the same picture, page by page; checked in phase 1 by comparing both
  at 1440 and 390 px — validated (Mathis, 2026-12-14)
- Coolify's Traefik serves a static container beside `api`, with its own certificate, as `server/deploy/COOLIFY.md` plans
  for the API; checked with the same throwaway page — validated (Mathis, 2026-12-14)

## Phases

### Phase 1: the eight pages can be visited on this Mac, the same as on the canvas
Services: web
Sensitive: no
Structure: `src/pages/` (one file per page, composition only), `src/sections/<page>/` (one block of a page: markup, style),
  `src/components/` (menu, footer, buttons, questions, mascot, keys, rail), `src/layouts/Page.astro` (head, fonts, menu,
  footer), `src/styles/tokens.css` generated from `packages/design/tokens.json` by `make tokens`. Pages → sections →
  components, never back.
Interfaces: `packages/design/generate.py` also writes `apps/web/src/styles/tokens.css`
- [x] `apps/web` with Astro, its `AGENTS.md`, `web` in `.claude/socle.json`, `make web`, a CI job
- [x] Tokens, fonts, layout, menu (computer and phone), footer
- [x] The eight pages, section by section
- [x] Reduced motion: every animation stops on its readable state
Verification: `make web` then `scripts/compare.sh`: each page at 1440 and 390 px beside its board, differences reviewed; no
  block changes height while animations play at 360, 390 and 1440 px (the check that caught a jump on 2026-12-14)

Added on 2026-12-14: the boards only exist at 1440 and 390 px, and scrolled sideways on a small laptop. In between, the same
two drawings are scaled to the window (`styles/zoom.css`), checked at eight widths by `compare.sh`.

### Phase 2: writing an article is adding one Markdown file
Services: web
Sensitive: no
Structure: `src/content/blog/<slug>.md`, `src/content.config.ts` (title, description, topic, cover letter, date, draft)
Interfaces: none
- [x] Collection, article page, list, « À lire ensuite » chosen by topic; a draft never reaches the built site
- [x] The first article, with its sources (Académie française, Apple), then two others for the opening; the remaining four stay
      drafts
- [ ] The three read by Mathis before going out
- [x] For search engines: title and description per page, canonical address, sitemap, feed, article data, sharing image
      drawn from the cover
Verification: a new Markdown file appears in the list, the sitemap and the feed; a draft in none; Lighthouse 95 or more in
  the four categories on the home page and the article, phone profile

Measured on 2026-12-14: 100 in performance, accessibility and best practices on both; search engines 69 and 66, whose only
fault is the `noindex` we want until Mathis says yes.

### Phase 3: the canvas shows the real site
Services: design, web
Sensitive: no
Structure: no new code beyond one module that turns a built page into a board
Interfaces: `site_boards.boards()` reads `apps/web/dist/`
- [x] Boards made from the built pages, both sizes, same file names so that links and comments stay
- [x] `site_*.py` deleted
Verification: `make canvas` gives the sixteen boards (twenty with the two other articles); opened online, menu and links lead
  from one to the other. Done on 2026-12-14: boards and pages differ by 0.1 % of their pixels at most

### Phase 4: every button does what it says
Services: web
Sensitive: no
Structure: `src/pages/{confidentialite,conditions,mentions-legales,404}.astro`
Interfaces: `/telecharger` leads to the current installer, one line to change per version
- [x] Phone: « Envoyer le lien sur mon Mac » opens the sharing sheet, and copies the link where there is none
- [x] Monthly or yearly price; « Télécharger »; « Windows » says it is not there yet
- [x] Privacy, conditions and legal notice written (`apps/web/src/content/legal/`)
- [ ] Their marked passages filled in by Mathis, then all three read by a lawyer
Verification: every link of the built site answers (link checker, 0 broken); each button tried on an iPhone and on a Mac

### Phase 5: the site answers on the beta address, hidden from search engines
Services: web
Sensitive: yes
Structure: `apps/web/deploy/`: image with the static files, compose file for Coolify's network, same `ship.sh` as the server
Interfaces: `souffle.<beta domain>` → the site; `api.souffle.<beta domain>` unchanged
- [x] Image, compose, deployment notes; strict content policy, cache, compression
- [x] `noindex` by a header, removed by one setting on the day Mathis says yes (removed on 2026-12-16)
- [ ] Online on the VPS: waits for Mathis's yes
Verification: the address answers 200 with a valid certificate and `X-Robots-Tag: noindex`; the API and the other sites of
  the VPS answer as before

## Out of scope
- Paying on the site: `tasks/billing/plan.md`.
- English: the interface is French; the folders leave room for it.
- Reviews and the video: real ones only, when testers have given them.

## Rollback
Static files: the previous image is put back by its tag. Nothing is stored.

# Putting the public site online

On the VPS that Coolify already holds, next to the API and independent of it: one container that serves files, behind Coolify's
Traefik. Nothing of Coolify changes. `<host>` is the VPS's name in the Mac's SSH configuration.

The site is files, as the back office: no image is built for it. On the VPS, Docker Hub's `caddy:2` reads the pages in
`/opt/souffle/site`, the installers in `/opt/souffle/installer`, and the `Caddyfile` of this folder, all read-only.

| File | What |
|---|---|
| `Caddyfile` | What every answer says: scripts from our files only, no service worker, what is kept and for how long. Sent from git at each deploy, never by a build |
| `pages.sh` | Runs `bun run test`, then writes the pages as one tar; the download page gives the command that installs the version it is told |
| `install.sh` | What that command runs on people's Macs: downloads the installer, checks it is signed with our certificate, puts the app in Applications. Served from the installers' folder, never from the pages |
| `install-test.sh` | Proves `install.sh` on a Mac, with a site and folders of its own; CI runs it. Run it after any change there |
| `compose.yaml` | The container (`caddy:2`, no capability), its three folders and its address for Traefik |
| `ship.sh` | Refuses an installer that `install.sh` would refuse, sends it to its folder with `install.sh`, then `pages.sh` and the pages to the VPS's `souffle-deploy-apply`, which checks them, puts them in place and takes them back if Caddy does not start |
| `test.sh` | Proves the pages, the Caddyfile and the installer on this Mac behind a real Traefik. Run it after any change here; `deploy/vps/test.sh` proves how the VPS receives them |

## First time

1. The DNS: `trysouffle.com` and `www.trysouffle.com` point to the VPS, nothing in AAAA (the beta address `souffle.<old domain>` did on
   2026-12-14). The address comes from `site` in `astro.config.mjs`.
2. `./test.sh` passes.
3. On the VPS, `deploy/vps/install.sh` has been run ([deploy/vps/README.md](../../../deploy/vps/README.md), « Once, on the
   VPS »): `ship.sh` hands the pages to the script it installs.
4. `./ship.sh <host> none`, or with the installer: `make dmg` at the root, then `./ship.sh <host> ../../macos/dist/Souffle-<version>.dmg`.

- **Check**: `curl -sI https://trysouffle.com` gives `200`, a `content-security-policy` and no `x-robots-tag`, without a certificate warning;
  the API and the other sites of the VPS answer as before.
- **If not**: on the VPS, as root, `docker logs --tail 50 coolify-proxy` for the certificate, and in `/opt/souffle/web`,
  `docker compose logs --tail 50`; what a refused deploy said is in `/var/lib/souffle-deploy/site.log`.

## Update

A merge to `main` that changes `apps/web/` or `packages/design/` deploys the site, once CI has passed and Mathis has approved
the run in GitHub (Actions › Deploy, environment `production`; set up once with
[deploy/vps/README.md](../../../deploy/vps/README.md)). Its download page gives the installer of the latest GitHub release, or says
the app is coming if there is none.

**The installer never travels with the pages.** It lives in `/opt/souffle/installer` on the VPS, which no deploy writes: a
deploy of the pages cannot remove it. A new version, in this order: a GitHub release that holds `Souffle-<version>.dmg` (built by
`make dmg` on the Mac that has the « Souffle Dev » certificate), then at once `./ship.sh <host> ../../macos/dist/Souffle-<version>.dmg`
from the Mac, which sends the installer and `install.sh`, then the site that gives them. The other way round, a deploy from GitHub in
between would take the command off the page. Until the file is there, the VPS refuses pages that give
it (`the pages give Souffle-<version>.dmg, which is not in /opt/souffle/installer`), from GitHub as from the Mac. Older
installers stay in the folder until removed by hand: remove one that has a known flaw, since a page could still give it. `install.sh`
never puts an older version over a newer one, so going back means a new version number.

**`install.sh` goes with the installer, not with the pages**: a change merged to `main` is online only after the next `ship.sh`
with an installer. It accepts one certificate, « Souffle Dev », which lives in the keychain of Mathis's Mac and in its backup: lost,
no new version passes until `install.sh` names another, and every Mac asks for Accessibility again.

The fallback, from the Mac: the same command as the first time. Give the installer **every time**: with `none`, the download
page goes back to « the app is coming » (the file stays on the VPS).

## Back

A deploy whose Caddy does not start is taken back on the VPS itself: the pages, the `compose.yaml` and the `Caddyfile` of
before. To go back later, to the pages of the deploy before, as root on the VPS (the folder is emptied, never replaced:
Caddy holds the folder itself; `cp -r`, never `cp -a`: the files must get the date of now, below):

```sh
cd /opt/souffle && [ -n "$(ls -A site.before)" ] && find site -mindepth 1 -delete && cp -r site.before/. site/ \
  && cp /var/lib/souffle-deploy/site.before.tag /var/lib/souffle-deploy/site.tag
```

- **If** it prints nothing and changes nothing, `site.before` is empty (the last deploy was taken back): ship the older
  commit again from the Mac.

Further back: `git switch --detach <old commit>`, then `./ship.sh`. `docker compose down` in `/opt/souffle/web` takes the site
off and touches nothing else. After a bad build of the site, the next deploy leaves none of its pages in
`/opt/souffle/site`; they wait in `site.before`, served by nothing, until the deploy after (`rm -rf /opt/souffle/site.before`
removes them now). A browser that opened them keeps the data they stored there, and nothing that runs: no service
worker, since the `Caddyfile` answers 403 to a browser that fetches one (`Service-Worker: script`); and no cached
file, since every answer is `no-cache`, the scripts and styles of `/_astro` included (their names hold a hash, which
nothing checks: kept for a year, a file of a bad build would run again under clean pages whose build gives it the same
name). A browser asks again at each visit, and gets the file only when it changed. What tells it is
Caddy's `ETag`, the file's date and size, never its content: so `apply.sh` dates every file itself when it puts pages in place
or takes them back. With the dates of the build, a bad file of the same name, size and date would have been kept.

## Moving to Souffle's own domain

Decided by Mathis on 2026-12-15: Souffle gets its own domain before the site opens to all. Chosen: **`trysouffle.com`**,
bought by Mathis on 2026-12-15. Google learns an address once: the switch happened while the site still answered `noindex`, before
it opened. Every address below changes in the same chantier, until `git grep` finds the old beta host name nowhere.

| Where | What | State |
|---|---|---|
| `apps/web/astro.config.mjs` (`site`), `apps/web/scripts/links.mjs` (`SITE`, `ADDRESS`) | The site's address: canonical links, sitemap, feed, sharing pictures | Done (2026-12-15) |
| `apps/web/deploy/Caddyfile`, `apps/web/deploy/compose.yaml` | Traefik brings `trysouffle.com` and `www.trysouffle.com` and certifies both; Caddy sends `www.` to the bare address (301) | Done (2026-12-15) |
| `apps/macos/Sources/Souffle/System/SouffleSite.swift` | The links to the conditions and privacy pages |  |
| `apps/macos/Sources/SouffleCore/API/SouffleAPIRequest.swift` (`releaseBaseURL`) | The API the app calls, `api.<domain>` | Done (2026-12-16) |
| `apps/api/deploy/.env` on the VPS | `SOUFFLE_PUBLIC_URL`, `SOUFFLE_ADMIN_URL`, `SOUFFLE_MAIL_FROM` |  |
| DNS | A/AAAA for the site, `api.` and `admin.`; SPF, DKIM and DMARC for the sending address |  |
| Stripe | The return addresses of the checkout and the customer portal |  |
| `src/content/legal/` | The address and the e-mail written in the three legal pages |  |
| `tasks/server/plan.md`, `tasks/feedback/plan.md` | The old names in the plans |  |

Then, the same day:

1. Google Search Console: add a **domain** property (it covers `www.`, `api.` and `admin.`), prove it with the TXT record
   it gives, and submit `https://<domain>/sitemap-index.xml`.
2. Bing Webmaster Tools: import the property from Search Console (it also feeds DuckDuckGo and Ecosia).
3. The old address answers a permanent redirect (301) to the new one, page by page, for at least a year.

## The day the site opens to all

Decided by Mathis on 2026-12-16: nothing is hidden any more. The `X-Robots-Tag` line of the `Caddyfile` is gone; the
site is read by search engines from its next deploy. `bun run test` still refuses a passage left to fill in (`<mark>`)
in `src/content/legal/` while that line is gone.

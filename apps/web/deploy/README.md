# Putting the public site online

On the VPS that Coolify already holds, next to the API and independent of it: one container that serves files, behind Coolify's
Traefik. Nothing is stored, nothing of Coolify changes. `<host>` is the VPS's name in the Mac's SSH configuration.

| File | What |
|---|---|
| `Caddyfile` | What every answer says: hidden from search engines, scripts from our files only, what is kept and for how long |
| `image.sh` | Runs `bun run test`, then builds the image: the pages, the installer if there is one, the Caddyfile |
| `compose.yaml` | The container and its address for Traefik |
| `ship.sh` | `image.sh`, sends it, starts it |
| `test.sh` | Proves all that on this Mac behind a real Traefik. Run it after any change here |

## First time

1. The DNS: `souffle.<domain>` points to the VPS, nothing in AAAA (done on 2026-12-14). The address comes from `site` in `astro.config.mjs`.
2. `./test.sh` passes.
3. `./ship.sh <host> none`, or with the installer: `make dmg` at the root, then `./ship.sh <host> ../../macos/dist/Souffle-<version>.dmg`.

- **Check**: `curl -sI https://souffle.<domain>` gives `200`, `x-robots-tag: noindex, nofollow`, without a certificate warning;
  the API and the other sites of the VPS answer as before.
- **If not**: on the VPS, as root, `docker logs --tail 50 coolify-proxy` for the certificate, and in `/opt/souffle/web`,
  `docker compose logs --tail 50`.

## Update

The same command. Give the installer **every time**: with `none`, the download page goes back to « the app is coming ».

## Back

An image that does not start is taken back by `ship.sh` itself. To go back later: `ship.sh` ends with the tag that ran before. On the VPS, as root, in `/opt/souffle/web`: write it in `.env` (`SOUFFLE_WEB_TAG=`), then
`docker compose up -d --no-build --wait`. If Coolify's nightly cleanup has removed that image, ship the old commit again from the
Mac. `docker compose down` takes the site off and touches nothing else.

## The day the site opens to all

Mathis's decision, and his alone. Every `<mark>` of `src/content/legal/` is filled in and a lawyer has read the three pages; then the
`X-Robots-Tag` line of the `Caddyfile` is deleted and the site shipped. `bun run test` refuses that line gone while a passage is missing.

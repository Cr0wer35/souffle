# Deploying from GitHub Actions

A merge to `main` puts the API, the back office and the site online once CI has passed and **Mathis has approved the run**.
`.github/workflows/deploy.yml` builds without any secret, then one job, in the GitHub environment `production`, sends what
changed to the VPS over SSH. On the VPS that key opens one script, and nothing else. The Mac scripts
(`server/deploy/ship.sh`, `ship-admin.sh`, `apps/web/deploy/ship.sh`) stay as the fallback.

| File | What |
|---|---|
| `install.sh` | Run once by Mathis, as root on the VPS: the user, its key, the two scripts below, sudo's rule. Prints the line for `DEPLOY_KNOWN_HOSTS` |
| `gate.sh` → `/usr/local/sbin/souffle-deploy-gate` | Forced by the key: accepts `version`, `api <tag>`, `admin <tag>`, `site <tag> <domain>`, nothing else |
| `apply.sh` → `/usr/local/sbin/souffle-deploy-apply` | Run as root by sudo: checks the tar on stdin, loads the image, does what the Mac scripts do on the VPS |
| `test.sh` | All of it on a throwaway Ubuntu on this Mac, over real SSH. Run it after any change here |

## Who can deploy

**Whoever can deploy can run any container on the VPS, so is root there.** The tar sent carries the image and, for the
api, the compose files and the scripts that cron runs as root. Nothing in `gate.sh` or `apply.sh` changes that: they make
sure the key does only what a deploy does, and that a broken or hostile tar is refused: more than 1 GiB or compressed,
links, devices, setuid bits, `..` or absolute names, an `image.tar` whose own names (read as Docker reads them) are not
exactly the expected `souffle-…:<tag>`. Any other tag that `docker load` still moves is put back, and the deploy refused.
The back office's files land as plain `0644` files. The real gate is GitHub:

- The environment `production` asks Mathis to approve every run, and takes runs from `main` only. Only the job that
  deploys is in it; it alone sees `DEPLOY_SSH_KEY`, `DEPLOY_HOST` and `DEPLOY_KNOWN_HOSTS`.
- A pull request, from a fork above all, runs `ci.yml` with a read-only token and no secret; `deploy.yml` runs only from
  the copy on `main`, after CI passed on a push to `main` of this repository, or by hand from `main`.
- The provider keys never go through GitHub: they stay in `/etc/souffle/secrets` on the VPS, written by hand. A deploy
  never touches them, nor `.env`.

Whoever gets Mathis's GitHub account can deploy. Two-factor authentication on it is what holds the rest.

## Once, on the VPS

After the first install of `server/deploy/COOLIFY.md` steps 1 and 2 (`/opt/souffle` does not need to exist yet).

1. On the Mac, a key for GitHub alone, never used elsewhere:

   ```sh
   ssh-keygen -t ed25519 -N '' -C souffle-github-deploy -f ~/.ssh/souffle-github-deploy
   ```

2. Send this folder and run `install.sh` with the public key, as root:

   ```sh
   scp -r deploy/vps <host>:souffle-vps
   ssh <host> "sudo ~/souffle-vps/install.sh '$(cat ~/.ssh/souffle-github-deploy.pub)' && rm -r ~/souffle-vps"
   ```

   - **Check**: no `WARNING` line, and the last line starts with `souffle-vps ssh-ed25519 `.
   - **If** a warning says `AllowUsers` does not name `souffle-deploy`: add it in `/etc/ssh/sshd_config`, then
     `sshd -t && systemctl reload ssh`.

3. In GitHub, environment `production`, three secrets:

   | Secret | Value |
   |---|---|
   | `DEPLOY_SSH_KEY` | the whole of `~/.ssh/souffle-github-deploy` (the private key) |
   | `DEPLOY_HOST` | the VPS's address or name, as GitHub reaches it on port 22 |
   | `DEPLOY_KNOWN_HOSTS` | the last line `install.sh` printed |

   Then delete the private key from the Mac: `rm ~/.ssh/souffle-github-deploy`. A new one is made if it is ever needed.

4. **Check**: Actions › Deploy › Run workflow, target `all`, approve. Its log starts with `on the VPS before:`. On a VPS where
   nothing of Souffle runs yet, the api ends with `first install:`: go on with COOLIFY.md step 4.

`install.sh` is run again, the same way, after any change to `gate.sh` or `apply.sh`: CI never changes them. Run again with
another key, it replaces the one before.

## What a run does

- **After CI on `main`**: each target whose paths changed since the commit of the last run that went through is built
  (`server/` → api; `apps/admin/`, `packages/design/` → admin; `apps/web/`, `packages/design/` → site). A run refused,
  failed or cancelled moves nothing: the next one carries its targets. A merge that changes none of them builds nothing
  and asks nothing. The deploy job asks the VPS what runs (`version`) and sends a target only if the VPS runs another
  commit, never one older than what runs. It warns about a target it did not build that the VPS runs at another commit
  than `main` (a deploy from the Mac): run it by hand.
- **By hand** (Actions › Deploy › Run workflow, from `main` only, on a commit where CI passed): the target chosen is built and
  sent, even if it runs already, unless the VPS runs newer. The site after a new GitHub release: target `site`.
- **Tags**: the last commit that changed the target's paths, 12 characters, as the Mac scripts tag them; the site adds the
  minute. The site takes the installer `Souffle-<version>.dmg` of the latest GitHub release, or none if there is none.
- **On the VPS**: the api is dumped before it starts (`backup.sh`, whose output stays in `/var/lib/souffle-deploy/backup.log`),
  and the image and files of before come back if the dump or the health check fails; the site comes back to the one before if it does not start; the back office's files join those of
  before. Each prints the tag that ran before. `.env` and `/etc/souffle/secrets` are never written, the api's logs never
  printed: the Actions log is public.

## Back

- One deploy: by hand on the VPS, as `server/deploy/RUNNING.md` « Rollback » and `apps/web/deploy/README.md` « Back » say,
  or with the Mac scripts from the older commit. The workflow never sends a commit older than what runs.
- The whole thing: on the VPS, as root, `userdel souffle-deploy && rm -r /home/souffle-deploy /etc/sudoers.d/souffle-deploy
  /usr/local/sbin/souffle-deploy-* /etc/souffle-deploy.conf /var/lib/souffle-deploy`; in GitHub, delete the three secrets.
  Nothing else of Souffle changes.
- The key leaked: run `install.sh` with a new one, replace `DEPLOY_SSH_KEY`. The old one opens nothing any more.

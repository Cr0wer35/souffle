// The installer the site gives. `apps/web/deploy/pages.sh` sets the version, and the VPS refuses pages that give an installer
// it does not have, so a button never promises a file that is not there.
const version = process.env.SOUFFLE_INSTALLER_VERSION;

export const INSTALLER = version ? { version, file: `/installation/Souffle-${version}.dmg` } : undefined;

/** Apple a vérifié l'app : macOS l'ouvre sans demander. À changer le jour où c'est fait (`apps/macos/scripts/make-dmg.sh`). */
export const IS_NOTARISED = false;

export const DOWNLOAD_PAGE = "/telecharger";

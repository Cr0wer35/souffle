// The installer the site gives. `apps/web/deploy/pages.sh` sets the version, and the VPS refuses pages that name an installer
// it does not have, so neither the button nor the command promises a file that is not there.
const version = process.env.SOUFFLE_INSTALLER_VERSION;

export const INSTALLER = version ? { version, file: `/installation/Souffle-${version}.dmg` } : undefined;

/** Apple a vérifié l’app : macOS l’ouvre sans demander, et la page donne le fichier à la place de la commande. À changer le
 *  jour où c’est fait (`apps/macos/scripts/make-dmg.sh`). */
export const IS_NOTARISED: boolean = false;

/** Collée dans le Terminal, elle installe la dernière version ; relancée, elle met à jour (`apps/web/deploy/install.sh`). */
export const INSTALL_COMMAND = "curl -fsSL https://trysouffle.com/install.sh | bash";

export const DOWNLOAD_PAGE = "/telecharger";

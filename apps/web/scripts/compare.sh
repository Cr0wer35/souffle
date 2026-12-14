#!/bin/bash
# Is the built site still the one that was drawn? Each page beside its board of the design canvas, at 1440 and 390 px,
# then two checks on the page alone: nothing changes height while it plays, nothing leaves a small phone's screen.
#
#   scripts/compare.sh [page…]        e.g. scripts/compare.sh accueil dictee ; every page without argument
#   BOARDS=<folder>                   the boards (default: what `make canvas` draws)
#   MOMENT=<ms>                       the instant at which both sides are frozen (default: 7000)
#
# Pictures go to compare/: board on the left, site in the middle, differences in red on the right.
set -euo pipefail
cd "$(dirname "$0")/.."
npm run build --silent -- --silent
exec node scripts/compare.mjs "$@"

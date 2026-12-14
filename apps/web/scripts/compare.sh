#!/bin/bash
# What did a change of style move? Each page beside its board of the last drawn design canvas, at 1440 and 390 px,
# then two checks on the page alone, from a small phone to a laptop: nothing changes height while it plays, nothing leaves the screen.
#
#   scripts/compare.sh [page…]        e.g. scripts/compare.sh accueil dictee ; every page without argument
#   BOARDS=<folder>                   the boards (default: what `make canvas` draws)
#   MOMENT=<ms>                       the instant at which both sides are frozen (default: 7000)
#
# Pictures go to compare/: board on the left, site in the middle, differences in red on the right.
set -euo pipefail
cd "$(dirname "$0")/.."
npm run build:released --silent -- --silent
exec node scripts/compare.mjs "$@"

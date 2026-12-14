#!/bin/bash
# The picture that a messaging app shows with a link, 1200 × 630, drawn by the site itself: the cover of each published
# article, and the top of the home page for everything else. Run it after adding an article or changing a cover.
# Pictures go to public/partage/ and are committed.
set -euo pipefail
cd "$(dirname "$0")/.."
npm run build --silent -- --silent
exec node scripts/sharing.mjs

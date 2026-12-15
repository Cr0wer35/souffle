# Souffle monorepo: one entry point for every app. Each target runs in its app folder.
# `make` alone lists the targets.

MACOS := apps/macos
WEB := apps/web
ADMIN := apps/admin

.PHONY: help test meeting-bench build app dmg tokens animations canvas web admin

help:
	@echo "make test   Swift tests of the macOS app (SouffleCore)"
	@echo "make meeting-bench  Record fake meetings through cuts, pauses and crashes (two minutes, nothing leaves this Mac)"
	@echo "make build  Release build of the macOS app"
	@echo "make app    Build $(MACOS)/dist/Souffle.app and open it"
	@echo "make dmg    Build $(MACOS)/dist/Souffle-<version>.dmg to share"
	@echo "make web    Public site on this Mac, redrawn at every change ($(WEB))"
	@echo "make admin  Back office on this Mac, against the API of this Mac ($(ADMIN))"
	@echo "make tokens Regenerate each app's theme from packages/design/tokens.json"
	@echo "make animations  Regenerate the Lottie animations and icons into the Mac app"
	@echo "make canvas LIVE=<canvas.json>  Redraw the design canvas from the real app and site, into $(CANVAS)/project"

test:
	cd $(MACOS) && ./scripts/test.sh

meeting-bench:
	cd $(MACOS) && ./scripts/meeting-bench/run.sh

build:
	cd $(MACOS) && swift build --build-system native -c release

app:
	cd $(MACOS) && ./scripts/bundle.sh && open dist/Souffle.app

dmg:
	cd $(MACOS) && ./scripts/make-dmg.sh

# The packages are installed again when the lockfile changes.
%/node_modules: %/bun.lock
	cd $* && bun install --frozen-lockfile && touch node_modules

web: $(WEB)/node_modules
	cd $(WEB) && bun --bun run dev

admin: $(ADMIN)/node_modules
	cd $(ADMIN) && bun --bun run dev

THEMES := $(MACOS)/Sources/Souffle/Brand/Theme.swift $(WEB)/src/styles/tokens.css $(ADMIN)/src/styles/tokens.css

tokens: $(THEMES)

# Regenerated only when the tokens or the generator change.
$(THEMES): packages/design/tokens.json packages/design/generate.py
	python3 packages/design/generate.py

animations:
	python3 packages/design/animations/generate.py

CANVAS := packages/design/canvas/out

# LIVE: the canvas.json being shown online (packages/design/AGENTS.md says how to get it and how to publish).
canvas: $(WEB)/node_modules
	@test -n "$(LIVE)" || { echo "usage: make canvas LIVE=<path of the live canvas.json>"; exit 1; }
	$(MACOS)/scripts/render-design.sh $(CANVAS)/render
	cd $(WEB) && bun --bun run build:released --silent
	cd $(WEB) && bun scripts/heights.mjs > $(abspath $(CANVAS))/render/site-heights.json
	python3 packages/design/canvas/build.py $(CANVAS)/render "$(LIVE)" $(CANVAS)

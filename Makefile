# Souffle monorepo: one entry point for every app. Each target runs in its app folder.
# `make` alone lists the targets.

MACOS := apps/macos

.PHONY: help test build app dmg tokens animations

help:
	@echo "make test   Swift tests of the macOS app (SouffleCore)"
	@echo "make build  Release build of the macOS app"
	@echo "make app    Build $(MACOS)/dist/Souffle.app and open it"
	@echo "make dmg    Build $(MACOS)/dist/Souffle-<version>.dmg to share"
	@echo "make tokens Regenerate each app's theme from packages/design/tokens.json"
	@echo "make animations  Regenerate the Lottie animations and icons into the Mac app"

test:
	cd $(MACOS) && ./scripts/test.sh

build:
	cd $(MACOS) && swift build --build-system native -c release

app:
	cd $(MACOS) && ./scripts/bundle.sh && open dist/Souffle.app

dmg:
	cd $(MACOS) && ./scripts/make-dmg.sh

THEME := $(MACOS)/Sources/Souffle/Brand/Theme.swift

tokens: $(THEME)

# Regenerated only when the tokens or the generator change.
$(THEME): packages/design/tokens.json packages/design/generate.py
	python3 packages/design/generate.py

animations:
	python3 packages/design/animations/generate.py

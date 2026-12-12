# Souffle monorepo: one entry point for every app. Each target runs in its app folder.
# `make` alone lists the targets.

MACOS := apps/macos

.PHONY: help test build app dmg

help:
	@echo "make test   Swift tests of the macOS app (SouffleCore)"
	@echo "make build  Release build of the macOS app"
	@echo "make app    Build $(MACOS)/dist/Souffle.app and open it"
	@echo "make dmg    Build $(MACOS)/dist/Souffle-<version>.dmg to share"

test:
	cd $(MACOS) && ./scripts/test.sh

build:
	cd $(MACOS) && swift build --build-system native -c release

app:
	cd $(MACOS) && ./scripts/bundle.sh && open dist/Souffle.app

dmg:
	cd $(MACOS) && ./scripts/make-dmg.sh
